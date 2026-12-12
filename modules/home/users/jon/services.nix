{
  config,
  lib,
  pkgs,
  ...
}: {
  # GitHub starts scheduled workflows hours late; a dispatched run starts at once.
  options.services.nixos-lock-dispatch.enable =
    lib.mkEnableOption "a nightly dispatch of the nixos repository's flake.lock workflow";

  config.systemd.user.timers.nixos-repo-sync = {
    Unit.Description = "Best-effort sync of /etc/nixos";
    Timer = {
      OnCalendar = "03:15";
      RandomizedDelaySec = "30min";
      Persistent = true;
    };
    Install.WantedBy = ["timers.target"];
  };

  config.systemd.user.services.nixos-repo-sync = {
    Unit.Description = "Best-effort sync of /etc/nixos";
    Service = {
      Type = "oneshot";
      WorkingDirectory = "/etc/nixos";
      ExecStart = lib.getExe (pkgs.self.mkScript {
        name = "nixos-repo-sync";
        path = [pkgs.git];
        text = ''
          if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            echo "Skipping /etc/nixos sync: not a git work tree"
            exit 0
          fi

          if ! git diff --quiet || ! git diff --cached --quiet; then
            echo "Skipping /etc/nixos sync: repository has local changes"
            exit 0
          fi

          if [[ -n "$(git ls-files --others --exclude-standard)" ]]; then
            echo "Skipping /etc/nixos sync: repository has untracked files"
            exit 0
          fi

          branch="$(git symbolic-ref --quiet --short HEAD || true)"
          if [[ -z "$branch" ]]; then
            echo "Skipping /etc/nixos sync: detached HEAD"
            exit 0
          fi

          git fetch --quiet origin "$branch"
          git pull --ff-only --quiet origin "$branch"
        '';
      });
    };
  };

  # Starts the run before kit's 02:00 Attic build and the workflow's 02:00 to
  # 05:00 push block. GitHub's own schedule stays as the fallback.
  config.systemd.user.timers.nixos-lock-dispatch = lib.mkIf config.services.nixos-lock-dispatch.enable {
    Unit.Description = "Start the nixos flake.lock workflow nightly";
    Timer = {
      OnCalendar = "00:30";
      Persistent = true;
    };
    Install.WantedBy = ["timers.target"];
  };

  config.systemd.user.services.nixos-lock-dispatch = lib.mkIf config.services.nixos-lock-dispatch.enable {
    Unit = {
      Description = "Start the nixos flake.lock workflow";
      Wants = ["gh-token-config.service"];
      After = ["gh-token-config.service"];
      StartLimitIntervalSec = "2h";
      StartLimitBurst = 4;
    };
    Service = {
      Type = "oneshot";
      Restart = "on-failure";
      RestartSec = "15min";
      ExecStart = lib.getExe (pkgs.self.mkScript {
        name = "nixos-lock-dispatch";
        path = [pkgs.gh];
        text =
          # bash
          ''
            gh workflow run update-flake-lock.yml -R suderman/nixos
          '';
      });
    };
  };
}
