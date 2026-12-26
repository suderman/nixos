# services.rainbowbear.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.rainbowbear;
  # The family's three games, which anybody at home can join and leave.
  games = lib.genAttrs ["1" "2" "3"] (n: {
    port = cfg.port + lib.toInt n;
    note = "/run/rainbowbear-game/${n}/note.json";
  });
in {
  options.services.rainbowbear = {
    enable = lib.mkEnableOption "Rainbow Bear Adventures in the browser";

    # The game's checkout fills this in with ./run web publish, so an update
    # needs no rebuild here. Its current link points at the release being served.
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/rainbowbear";
      description = "Directory holding the published release.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "jon";
      description = "Existing host user that publishes the game.";
    };

    savesDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/rainbowbear-games";
      description = "Directory holding what the three games at home have saved.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8062;
      description = "Loopback port for nginx. The three games use the ports after it.";
    };

    name = lib.mkOption {
      type = lib.types.str;
      default = "rainbowbear";
      description = "Private Traefik proxy name.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Published again from Git, so no snapshots or backups.
    persist.scratch.directories = [
      {
        directory = cfg.dataDir;
        inherit (cfg) user;
        group = "users";
        mode = "0755";
      }
    ];

    persist.storage.directories = [
      {
        directory = cfg.savesDir;
        inherit (cfg) user;
        group = "users";
        mode = "0755";
      }
    ];

    # Each runs the published release with the engine published beside it, and
    # starts again by itself when a new release is there and nobody is playing.
    systemd.services = lib.mapAttrs' (n: game:
      lib.nameValuePair "rainbowbear-game-${n}" {
        description = "Rainbow Bear Adventures, game ${n} at home";
        wantedBy = ["multi-user.target"];
        after = ["network.target"];
        unitConfig.ConditionPathExists = ["${cfg.dataDir}/current/opening.pck" "${cfg.dataDir}/engine"];
        environment = {
          HOME = "${cfg.savesDir}/${n}";
          XDG_DATA_HOME = "${cfg.savesDir}/${n}";
          XDG_CONFIG_HOME = "${cfg.savesDir}/${n}/config";
          XDG_CACHE_HOME = "${cfg.savesDir}/${n}/cache";
        };
        serviceConfig = {
          ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${cfg.savesDir}/${n}";
          ExecStart = "${cfg.dataDir}/engine/bin/godot4 --headless --xr-mode off --max-fps 60 --main-pack ${cfg.dataDir}/current/opening.pck -- server house ${game.note} port ${toString game.port} release ${cfg.dataDir}/current";
          User = cfg.user;
          Group = "users";
          RuntimeDirectory = "rainbowbear-game/${n}";
          Restart = "always";
          RestartSec = 1;
          ProtectSystem = "strict";
          ReadWritePaths = [cfg.savesDir];
          ProtectHome = true;
          PrivateTmp = true;
          PrivateDevices = true;
          NoNewPrivileges = true;
          IPAddressAllow = "localhost";
          IPAddressDeny = "any";
        };
      })
    games;

    services.nginx.enable = true;
    services.nginx.virtualHosts.${cfg.name} = {
      listen = [
        {
          addr = "127.0.0.1";
          inherit (cfg) port;
        }
      ];
      root = "${cfg.dataDir}/current";
      # Browsers only allow threads to a page isolated by the first two headers.
      # They keep every file, and ask whether it changed before using it.
      extraConfig = ''
        add_header Cross-Origin-Opener-Policy same-origin always;
        add_header Cross-Origin-Embedder-Policy require-corp always;
        add_header Cache-Control no-cache always;
        gzip_static on;
        sendfile on;
      '';

      # The way into each game, and the note that says who is in it. A page
      # from anywhere else has no business there. The desktop and the headset do not say where they are from.
      locations =
        lib.concatMapAttrs (n: game: {
          "= /game/${n}" = {
            proxyPass = "http://127.0.0.1:${toString game.port}";
            proxyWebsockets = true;
            extraConfig = ''
              set $from $http_origin;
              if ($from = "https://${config.services.traefik.lib.mkHostName cfg.name}") { set $from ""; }
              if ($from != "") { return 403; }
              proxy_read_timeout 1h;
              proxy_buffering off;
            '';
          };
          "= /game/${n}.json" = {
            alias = game.note;
            extraConfig = "add_header Cache-Control no-store always;";
          };
        })
        games;
    };

    services.traefik = {
      enable = true;
      proxy.${cfg.name} = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}
