{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}: let
  cfg = config.services.recall;
  home = "${config.home.homeDirectory}/${cfg.dataDir}";
in {
  options.services.recall = {
    enable = lib.mkEnableOption "Recall CLI and persistent data";
    bluebubbles.enable = lib.mkEnableOption "Recall BlueBubbles capture";
    telegram.enable = lib.mkEnableOption "Recall Telegram TDLib capture";
    gmessages.enable = lib.mkEnableOption "Recall Google Messages capture through gmcli";
    package = lib.mkOption {
      type = lib.types.package;
      default = perSystem.recall.default;
      description = "Recall CLI package.";
    };
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = ".local/share/recall";
      description = "Recall data directory relative to the home directory.";
    };
    refresh = {
      enable = lib.mkEnableOption "a frequent Recall chat refresh for `recall waiting`";
      interval = lib.mkOption {
        type = lib.types.str;
        default = "15min";
        description = "Time between refreshes, as a systemd time span.";
      };
    };
    nightly = {
      enable = lib.mkEnableOption "the nightly Recall capture, replay, index and journal draft";
      author = lib.mkOption {
        type = lib.types.str;
        description = "Journal author name, matching config/journal/people.toml.";
      };
      onCalendar = lib.mkOption {
        type = lib.types.str;
        default = "*-*-* 04:30";
        description = "systemd calendar expression for the nightly run.";
      };
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      home.packages = [cfg.package];
      home.sessionVariables = {
        RECALL_ROOT = "${home}/archive";
        RECALL_RELOCATION_MAP = "${home}/relocation.json";
      };
      persist.storage.directories = [
        {
          directory = cfg.dataDir;
          mode = "0700";
        }
      ];

      # Keep the private source config and acquired bytes outside the Nix store.
      # The existing config must bind to 127.0.0.1:8042 and require its webhook token.
      systemd.user.services = let
        hardening = {
          UMask = "0077";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = "read-only";
        };
      in
        lib.mkIf cfg.bluebubbles.enable {
          recall-bluebubbles = {
            Unit = {
              Description = "Recall BlueBubbles webhook receiver";
              After = ["network-online.target"];
              Wants = ["network-online.target"];
              ConditionPathExists = "${config.home.homeDirectory}/${cfg.dataDir}/bluebubbles/config/sources/bluebubbles.toml";
              StartLimitIntervalSec = 60;
              StartLimitBurst = 5;
            };
            Service =
              hardening
              // rec {
                Type = "simple";
                WorkingDirectory = "${config.home.homeDirectory}/${cfg.dataDir}/bluebubbles";
                ExecStart = "${cfg.package}/bin/recall capture bluebubbles serve --skip-recovery --root ${WorkingDirectory}";
                UnsetEnvironment = "PYTHONPATH";
                Restart = "on-failure";
                RestartSec = 5;
                # Persistence bind mounts need both paths writable inside the sandbox.
                ReadWritePaths = ["${config.home.homeDirectory}/${cfg.dataDir}" "${config.persist.storage.path}/${cfg.dataDir}"];
              };
            Install.WantedBy = ["default.target"];
          };

          recall-bluebubbles-tunnel = {
            Unit = {
              Description = "Recall BlueBubbles loopback SSH tunnel";
              After = ["network-online.target" "recall-bluebubbles.service"] ++ lib.optional config.services.ssh-agent.enable "ssh-agent.service";
              Wants = ["network-online.target" "recall-bluebubbles.service"] ++ lib.optional config.services.ssh-agent.enable "ssh-agent.service";
              StartLimitIntervalSec = 60;
              StartLimitBurst = 5;
            };
            Service =
              hardening
              // {
                Type = "simple";
                Environment = "SSH_AUTH_SOCK=%t/${config.programs.ssh.agentSocket}";
                ExecStart = "${pkgs.openssh}/bin/ssh -F /dev/null ${lib.concatMapStrings (k: "-i %h/${k.path} ") (flake.lib.identities.at flake).active.userSshPrivate}-i %h/.ssh/id_rsa -o IdentitiesOnly=yes -S none -o ControlMaster=no -o BatchMode=yes -o StrictHostKeyChecking=yes -o RemoteCommand=none -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -N -R 127.0.0.1:8042:127.0.0.1:8042 bub";
                Restart = "on-failure";
                RestartSec = 15;
              };
            Install.WantedBy = ["default.target"];
          };
        };
    }
    (lib.mkIf cfg.gmessages.enable {
      # gmcli holds the phone pairing (session.json) and its own archive; the nightly
      # copies changed rows with `recall capture gmessages`. Pair once with `gmcli auth`.
      home.packages = [perSystem.recall.gmcli];
      home.sessionVariables.GMCLI_STORE = "${home}/gmessages";
      systemd.user.services.recall-gmessages = {
        Unit = {
          Description = "Recall Google Messages sync through gmcli";
          # A lost pairing or session stops the unit; say so instead of going stale.
          OnFailure = lib.optional cfg.nightly.enable "recall-failure@%n.service";
          After = ["network-online.target"];
          Wants = ["network-online.target"];
          ConditionPathExists = "${home}/gmessages/session.json";
          StartLimitIntervalSec = 3600;
          StartLimitBurst = 5;
        };
        Service = {
          Type = "simple";
          UMask = "0077";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = "read-only";
          Environment = "GMCLI_STORE=${home}/gmessages";
          ExecStart = "${perSystem.recall.gmcli}/bin/gmcli sync --follow";
          Restart = "on-failure";
          RestartSec = 60;
          # Exit 3: Google ended the pairing. Restarting cannot fix it; run gmcli auth.
          RestartPreventExitStatus = 3;
          ReadWritePaths = ["${home}" "${config.persist.storage.path}/${cfg.dataDir}"];
        };
        Install.WantedBy = ["default.target"];
      };
    })
    (lib.mkIf cfg.telegram.enable {
      # Uses the TDLib session already saved under archive/data/state/telegram; a
      # lost session needs an interactive login, so a stale one-time code is unset.
      systemd.user.services.recall-telegram = {
        Unit = {
          Description = "Recall Telegram TDLib capture";
          # A lost pairing or session stops the unit; say so instead of going stale.
          OnFailure = lib.optional cfg.nightly.enable "recall-failure@%n.service";
          After = ["network-online.target"];
          Wants = ["network-online.target"];
          ConditionPathExists = "${home}/archive/config/sources/telegram.toml";
          StartLimitIntervalSec = 600;
          StartLimitBurst = 5;
        };
        Service = {
          Type = "simple";
          UMask = "0077";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = "read-only";
          WorkingDirectory = "${home}/archive";
          EnvironmentFile = "${home}/archive/.env";
          UnsetEnvironment = ["PYTHONPATH" "TELEGRAM_AUTH_CODE" "TELEGRAM_AUTH_PASSWORD"];
          ExecStart = "${cfg.package}/bin/recall capture telegram tdlib-daemon --root ${home}/archive --poll-seconds 30";
          Restart = "on-failure";
          RestartSec = 60;
          ReadWritePaths = ["${home}" "${config.persist.storage.path}/${cfg.dataDir}"];
        };
        Install.WantedBy = ["default.target"];
      };
    })
    (lib.mkIf cfg.nightly.enable {
      systemd.user.services.recall-nightly = {
        Unit = {
          Description = "Recall nightly capture, replay, index and journal draft";
          OnFailure = ["recall-failure@%n.service"];
          After = ["network-online.target"];
          Wants = ["network-online.target"];
        };
        Service = {
          Type = "oneshot";
          UMask = "0077";
          # Pi reads provider API keys from this file when configured.
          EnvironmentFile = "-${config.home.homeDirectory}/.pi/agent/.env";
          Environment =
            [
              "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
              "RECALL_HOME=${home}"
              "\"RECALL_AUTHOR=${cfg.nightly.author}\""
              "RECALL_RELOCATION_MAP=${home}/relocation.json"
              "RECALL_NODE_EXECUTABLE=${pkgs.nodejs-slim}/bin/node"
              "RECALL_PI_SDK=${perSystem.self.pi}/lib/node_modules/@earendil-works/pi-coding-agent/dist/index.js"
            ]
            ++ lib.optional (config.home.sessionVariables ? NOTMUCH_CONFIG)
            "NOTMUCH_CONFIG=${toString config.home.sessionVariables.NOTMUCH_CONFIG}";
          ExecStart = "${cfg.package}/bin/recall-nightly";
        };
      };
      systemd.user.services."recall-failure@" = {
        Unit.Description = "Notify Recall failure";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.curl}/bin/curl --fail --silent --show-error --max-time 20 --output /dev/null --header 'Title: Recall failure' --header 'Priority: high' --data 'Recall %i failed on %H. Check journalctl --user -u %i.' https://ntfy.hub/herdr";
        };
      };
      systemd.user.timers.recall-nightly = {
        Unit.Description = "Run the Recall nightly loop";
        Timer = {
          OnCalendar = cfg.nightly.onCalendar;
          Persistent = true;
        };
        Install.WantedBy = ["timers.target"];
      };
    })
    (lib.mkIf cfg.refresh.enable {
      # New Slack and Google Messages plus two days of chat replays; no index or model call.
      # It shares a lock with the nightly. Failures are left to the nightly's alert, since a
      # brief Slack outage every 15 minutes would otherwise page.
      systemd.user.services.recall-refresh = {
        Unit = {
          Description = "Recall chat refresh for recall waiting";
          After = ["network-online.target"];
          Wants = ["network-online.target"];
        };
        Service = {
          Type = "oneshot";
          UMask = "0077";
          Nice = 10;
          Environment = [
            "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
            "RECALL_HOME=${home}"
            "RECALL_RELOCATION_MAP=${home}/relocation.json"
          ];
          ExecStart = "${cfg.package}/bin/recall-refresh";
        };
      };
      systemd.user.timers.recall-refresh = {
        Unit.Description = "Refresh Recall chats every ${cfg.refresh.interval}";
        Timer = {
          OnBootSec = "5min";
          OnUnitInactiveSec = cfg.refresh.interval;
        };
        Install.WantedBy = ["timers.target"];
      };
    })
  ]);
}
