{
  config,
  lib,
  perSystem,
  osConfig,
  pkgs,
  ...
}: let
  inherit (lib) mkDefault mkIf concatMapStringsSep;
  cfg = config.programs.emacs;

  # Hosts without a desktop get the smaller terminal-only build.
  emacs =
    if config.desktop.enable
    then perSystem.emacs.default
    else perSystem.emacs.emacs-tty;

  # Use a writable checkout when one exists; otherwise use the bundled config.
  emacsPackage = pkgs.symlinkJoin {
    inherit (emacs) name meta;
    paths = [emacs];
    nativeBuildInputs = [pkgs.makeWrapper];
    postBuild = ''
      wrapProgram "$out/bin/emacs" \
        --run 'config_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/emacs"; if [ -f "$config_dir/init.el" ]; then set -- --init-directory "$config_dir" "$@"; fi'
    '';
  };

  terminalEditor = pkgs.self.mkScript {
    text =
      # bash
      ''
        ${builtins.readFile ./terminal-setup.sh}
        exec ${lib.getBin cfg.finalPackage}/bin/emacs --no-window-system "$@"
      '';
  };

  workspaceClient = pkgs.self.mkScript {
    name = "em-workspace-client";
    path = [cfg.finalPackage config.services.herdr.finalPackage pkgs.tmux pkgs.jq pkgs.coreutils pkgs.util-linux pkgs.procps pkgs.gnugrep];
    text = ''
      ${builtins.readFile ./terminal-setup.sh}
      EMACS_CLIENT=${lib.getBin cfg.finalPackage}/bin/emacsclient
      EMACS_SERVER=${lib.getBin cfg.finalPackage}/bin/emacs
      ${builtins.readFile ./emacs-workspace-client.sh}
    '';
  };

  # Archive with the checkout's own suderman/org-archive-old-done, so the timer
  # and SPC o A share one implementation. --dry-run lists without archiving.
  orgArchive = pkgs.self.mkScript {
    name = "org-archive-old";
    path = [cfg.finalPackage];
    text =
      # bash
      ''
        dry=nil
        [[ ''${1:-} == --dry-run ]] && dry=t
        init="''${XDG_CONFIG_HOME:-$HOME/.config}/emacs/init.el"
        [[ -f $init ]] || { echo "org-archive-old: no Emacs checkout at $init" >&2; exit 1; }
        exec emacs --batch -l "$init" --eval "(suderman/org-archive-old-done 7 $dry)"
      '';
  };

  # Fast-forward the Emacs checkout from GitHub, skipping any local work.
  emacsPull = pkgs.self.mkScript {
    name = "emacs-config-pull";
    path = [pkgs.git];
    text =
      # bash
      ''
        cd "''${XDG_CONFIG_HOME:-$HOME/.config}/emacs" || exit 0
        git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "Skipping: not a git work tree"; exit 0; }
        if ! git diff --quiet || ! git diff --cached --quiet || [[ -n "$(git ls-files --others --exclude-standard)" ]]; then
          echo "Skipping: the checkout has local changes"
          exit 0
        fi
        branch="$(git symbolic-ref --quiet --short HEAD || true)"
        [[ -n $branch ]] || { echo "Skipping: detached HEAD"; exit 0; }
        git fetch --quiet origin "$branch"
        git merge --ff-only --quiet "origin/$branch"
      '';
  };
in {
  options.programs.emacs.autoPull = lib.mkEnableOption "hourly fast-forwarding of ~/.config/emacs from its remote, skipped while it has local changes (for hosts where Emacs is not edited, such as bot)";
  options.programs.emacs.exportStyle = lib.mkEnableOption "exporting shared Emacs appearance to a synced file (enable on one desktop host only)";
  options.programs.emacs.archiveOrg = lib.mkEnableOption "nightly archiving of Org headings closed 7 or more days ago (enable on one host only, so Syncthing sees a single writer)";

  config = mkIf cfg.enable {
    # Only desktop hosts have the light/dark Stylix toggle the exporter reads.
    home.activation.emacsStyle = let
      fonts = config.stylix.fonts;
      schemes = osConfig.programs.stylix-theme-toggle;

      # Use Stylix's scheme parser and overrides for both light and dark palettes.
      palette = scheme: let
        inherit (builtins) toJSON;
        colors = (config.stylix.base16.mkSchemeAttrs scheme).override config.stylix.override;
        spacer = "\n                 ";
        paletteKeys = map (suffix: "base${suffix}") ["00" "01" "02" "03" "04" "05" "06" "07" "08" "09" "0A" "0B" "0C" "0D" "0E" "0F"];
      in "(${concatMapStringsSep spacer (key: ":${key} ${toJSON colors.withHashtag.${key}}") paletteKeys})";

      style =
        pkgs.writeText "emacs-style.el"
        # elisp
        ''
          ;;; style.el --- Generated from Nix/Stylix. Do not edit. -*- lexical-binding: t; -*-
          (setq suderman/system-style
                '(:mono-font ${builtins.toJSON fonts.monospace.name}
                  :fallback-font "Ioskeley Mono"
                  :variable-font ${builtins.toJSON fonts.serif.name}
                  :icon-font "Symbols Nerd Font Mono"
                  :font-size ${toString (fonts.sizes.terminal * 1.0)}
                  :palettes (:light ${palette schemes.lightScheme}
                             :dark ${palette schemes.darkScheme})))
        '';

      exportStyle = pkgs.self.mkScript {
        text =
          # bash
          ''
            style=${style}
            ${builtins.readFile ./export-style.sh}
          '';
      };
    in
      mkIf (cfg.exportStyle && config.desktop.enable) (lib.hm.dag.entryAfter ["writeBoundary"] ''
        $DRY_RUN_CMD ${exportStyle}
      '');

    # The Herdr app's spaces have no close event in hc; stop the em daemon of a
    # space with no live terminals left.
    systemd.user.services.em-sweep-hc = mkIf config.services.herdr.enable {
      Unit = {
        Description = "Stop Emacs daemons of closed Herdr app spaces";
        After = ["herdr.service"];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${lib.getExe workspaceClient} --sweep-hc";
      };
    };
    systemd.user.timers.em-sweep-hc = mkIf config.services.herdr.enable {
      Unit.Description = "Look for closed Herdr app spaces every five minutes";
      Timer.OnCalendar = "*:0/5";
      Install.WantedBy = ["timers.target"];
    };

    # Stop a session's em daemon when tmux closes the session. setsid lets the
    # stop outlive a server that exits with its last session.
    programs.tmux.extraConfig = ''
      set-hook -g session-closed[90] {
        run-shell "${pkgs.util-linux}/bin/setsid -f ${lib.getExe workspaceClient} --stop-tmux '#{socket_path}' '#{hook_session}' >/dev/null 2>&1"
      }
    '';

    programs.emacs.package = mkDefault emacsPackage;

    home.packages = lib.optional cfg.archiveOrg orgArchive;

    systemd.user.services.emacs-config-pull = mkIf cfg.autoPull {
      Unit.Description = "Fast-forward ~/.config/emacs from its remote";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe emacsPull;
      };
    };

    systemd.user.timers.emacs-config-pull = mkIf cfg.autoPull {
      Unit.Description = "Fast-forward ~/.config/emacs hourly";
      Timer = {
        OnCalendar = "hourly";
        RandomizedDelaySec = "5min";
        Persistent = true;
      };
      Install.WantedBy = ["timers.target"];
    };

    systemd.user.services.org-archive = mkIf cfg.archiveOrg {
      Unit.Description = "Archive Org headings closed 7 or more days ago";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe orgArchive;
      };
    };

    systemd.user.timers.org-archive = mkIf cfg.archiveOrg {
      Unit.Description = "Archive old finished Org headings nightly";
      Timer = {
        OnCalendar = "*-*-* 04:00:00";
        Persistent = true;
      };
      Install.WantedBy = ["timers.target"];
    };

    # Emacs loads the generated palettes itself and follows toolkit-theme changes.
    stylix.targets.emacs.enable = false;

    home.sessionVariables = {
      EDITOR = terminalEditor;
      VISUAL = terminalEditor;
    };

    # Every host keeps a shared default daemon: desktops start it with the
    # graphical session, headless hosts at boot through user lingering.
    # tmux sessions, Herdr workspaces and Herdr app spaces use em's
    # per-workspace daemons instead.
    services =
      {
        emacs = {
          enable = mkDefault true;
          client.enable = mkDefault config.desktop.enable;
          startWithUserSession = mkDefault (
            if config.desktop.enable
            then "graphical"
            else true
          );
        };
      }
      # keyd's options exist only in the desktop layer, so mkIf cannot guard them.
      // lib.optionalAttrs config.desktop.enable {
        keyd.windows."emacs" = {
          "super.w" = "A-w"; # close window, tab, or frame
          "super.t" = "macro(C-x t 2)"; # new tab
          "super.r" = "f5"; # reload
        };
      };

    # Disconnecting em's client keeps its daemon. In that frame,
    # M-x save-buffers-kill-emacs shuts it down with Emacs's save prompts.
    home.shellAliases = {
      em = "${lib.getExe workspaceClient}";
      ema = "${terminalEditor}";
      emd = ''${terminalEditor} --init-directory "$PWD"'';
    };

    # Back up the config, but keep package and runtime state in scratch storage.
    persist.storage.directories = [".config/emacs"];
    persist.scratch.directories = [
      ".local/share/emacs"
      ".local/state/emacs"
      ".local/state/emacs-workspaces"
    ];
  };
}
