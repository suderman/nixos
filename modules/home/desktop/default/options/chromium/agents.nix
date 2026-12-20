{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}: let
  cfg = config.programs.chromium;
  inherit (config.lib.chromium) switches;
  inherit (perSystem.self) mkApplication mkScript;
  dataDir = ".config/chromium";
  webTypes = ["x-scheme-handler/http" "x-scheme-handler/https" "text/html" "application/xhtml+xml"];
in {
  options.programs.chromium.agentDefault = lib.mkEnableOption "Chromium Agent as the default browser";
  options.programs.chromium.agentKeepAlive = lib.mkEnableOption "visits to the sites open in Chromium Agent every 4 hours, so their sign-ins do not idle out";

  config = lib.mkIf cfg.enable {
    # Persist reboots but skip backups
    persist.scratch.directories = ["${dataDir}-agent"] ++ lib.optional cfg.agentKeepAlive ".local/state/chromium-agent";

    # Isolated agent variant of chromium with remote debugging port
    home.packages = [
      (mkApplication {
        name = "chromium-agent";
        desktopName = "Chromium Agent";
        genericName = "Web Browser";
        categories = ["Network" "WebBrowser"];
        icon = "chromium";
        path = lib.optional (!cfg.agentDefault) pkgs.procps;
        text =
          ''
            data_dir="${cfg.dataDir}-agent"
            mkdir -p "$data_dir"
          ''
          # Keep the explicit agent launcher behavior for users who don't use it as their browser.
          + lib.optionalString (!cfg.agentDefault) ''
            profile_pattern="[c]hromium.*--user-data-dir=$data_dir"

            if pgrep -f -- "$profile_pattern" >/dev/null; then
              pkill -TERM -f -- "$profile_pattern" || true
              for _ in {1..50}; do
                pgrep -f -- "$profile_pattern" >/dev/null || break
                sleep 0.1
              done
              pkill -KILL -f -- "$profile_pattern" || true
            fi
            rm -f "$data_dir"/Singleton{Cookie,Lock,Socket}
            rm -rf "$data_dir/Default/Sessions"
            rm -f "$data_dir/Default"/{Current,Last}\ {Session,Tabs}
          ''
          + ''
            ln -sfnT "${cfg.dataDir}/External Extensions" "$data_dir/External Extensions"
          ''
          + "exec ${lib.getExe cfg.package} "
          + toString (
            switches
            ++ [
              "--class=chromium-agent"
              ''--user-data-dir=${cfg.dataDir}-agent''
              ''--disk-cache-dir=${cfg.runDir}-agent''
              ''--profile-directory=Default''
              "--remote-debugging-port=${toString cfg.remoteDebuggingPort}"
            ]
          )
          + " \"$@\"";
      })
    ];

    xdg = lib.mkIf cfg.agentDefault {
      dataFile."applications/chromium-agent.desktop".source = "${pkgs.makeDesktopItem {
        name = "chromium-agent";
        desktopName = "Chromium Agent";
        genericName = "Web Browser";
        exec = "chromium-agent %U";
        icon = "chromium";
        categories = ["Network" "WebBrowser"];
        mimeTypes = webTypes;
      }}/share/applications/chromium-agent.desktop";
      mimeApps.defaultApplications = lib.genAttrs webTypes (_: ["chromium-agent.desktop"]);
    };

    # Each site open in a tab gets a signed-in visit; sites that answer with a sign-in page
    # are listed in the journal (journalctl --user -u chromium-agent-keep-alive). Those that
    # keep failing go in sign-ins.json, which June reads with her `signIns` setting.
    systemd.user.services.chromium-agent-keep-alive = lib.mkIf cfg.agentKeepAlive {
      Unit.Description = "Visit the sites open in Chromium Agent so their sign-ins stay alive";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe (mkScript {
          name = "chromium-agent-keep-alive";
          path = [pkgs.nodejs_24];
          text = "exec node ${./keep-alive.mjs} ${toString cfg.remoteDebuggingPort} ${lib.escapeShellArg "${config.xdg.stateHome}/chromium-agent/sign-ins.json"}";
        });
      };
    };
    systemd.user.timers.chromium-agent-keep-alive = lib.mkIf cfg.agentKeepAlive {
      Unit.Description = "Visit the sites open in Chromium Agent every 4 hours";
      Timer = {
        OnBootSec = "30min";
        OnUnitActiveSec = "4h";
        RandomizedDelaySec = "10min";
      };
      Install.WantedBy = ["timers.target"];
    };

    wayland.windowManager.hyprland.lua = {
      env.BROWSER = lib.mkIf cfg.agentDefault "chromium-agent";
      features.chromium-agent = ''
        hl.on("hyprland.start", function()
          hl.dispatch(hl.dsp.exec_cmd("chromium-agent --no-startup-window"))
        end)
      '';
    };
  };
}
