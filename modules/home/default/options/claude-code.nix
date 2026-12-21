# programs.claude-code.enable = true;
{
  config,
  lib,
  perSystem,
  pkgs,
  ...
}: let
  cfg = config.programs.claude-code;
  # Where June keeps numbered logins (claude1, claude2) she holds the claude name and picks the account.
  juneOwns = config.programs.june.accounts.enable or false;
  launchClaude = ''
    # Keep the daemon entrypoint and caller-selected permissions intact.
    if [[ ''${1-} == daemon ]]; then
      exec ${lib.getExe cfg.package} "$@"
    fi
    for arg in "$@"; do
      case "$arg" in
        --permission-mode|--permission-mode=*|--dangerously-skip-permissions|--allow-dangerously-skip-permissions)
          exec ${lib.getExe cfg.package} "$@" ;;
        --) break ;;
      esac
    done
    exec ${lib.getExe cfg.package} --permission-mode bypassPermissions "$@"
  '';
  accountsDir = "${config.home.homeDirectory}/.local/state/june/accounts";
in {
  options.programs.claude-code.apiKeys = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = ''
      Agenix secret of KEY=value lines holding a one-year token, as `claudeN setup-token` prints it, for each June
      account: CLAUDE1_OAUTH_TOKEN for claude1, and so on. A /login sign-in ends at a fixed time however often it is
      used; this token keeps the account signed in for a year. claude-code-env places each as .oauth-token in its
      account folder, where the launcher exports it as CLAUDE_CODE_OAUTH_TOKEN and June reads it for status and quota.
      Such a session has no claude.ai connectors, artifacts or Remote Control.
    '';
  };

  config = lib.mkIf cfg.enable {
    age.secrets = lib.mkIf (juneOwns && cfg.apiKeys != null) {
      claude-code-env.rekeyFile = cfg.apiKeys;
    };

    # Each CLAUDEn_OAUTH_TOKEN line becomes claudeN's .oauth-token; an account the file no longer names loses its own.
    systemd.user.services.claude-code-env = lib.mkIf (juneOwns && cfg.apiKeys != null) {
      Unit = {
        Description = "Place June's Claude account tokens";
        Requires = ["agenix.service"];
        After = ["agenix.service"];
        X-Restart-Triggers = ["${cfg.apiKeys}"];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.self.mkScript {
          text =
            # bash
            ''
              keys="${config.age.secrets.claude-code-env.path}"
              [ -r "$keys" ] || { echo "Missing Claude agenix env file: $keys" >&2; exit 1; }
              umask 077
              placed=" "
              while IFS= read -r line; do
                [[ $line =~ ^CLAUDE([0-9]+)_OAUTH_TOKEN=(.+)$ ]] || continue
                dir="${accountsDir}/claude''${BASH_REMATCH[1]}"
                mkdir -p "$dir"
                tmp=$(mktemp "$dir/.oauth-token.XXXXXX")
                printf '%s\n' "''${BASH_REMATCH[2]}" >"$tmp"
                mv "$tmp" "$dir/.oauth-token"
                placed+="claude''${BASH_REMATCH[1]} "
              done <"$keys"
              for token in "${accountsDir}"/claude*/.oauth-token; do
                [ -e "$token" ] || [ -L "$token" ] || continue
                account=$(basename "$(dirname "$token")")
                [[ $placed == *" $account "* ]] || rm -f "$token"
              done
            '';
        };
      };
      Install.WantedBy = ["default.target"];
    };

    programs.claude-code.package = lib.mkDefault perSystem.llm-agents.claude-code;

    # Keep the pre-26.11 location, which the persistence below expects.
    programs.claude-code.configDir = "${config.home.homeDirectory}/.claude";

    # Keep settings and login state writable and owned by Claude and june harness apply.
    persist.storage = {
      directories = [
        {
          directory = ".claude";
          mode = "0700";
        }
        {
          directory = ".local/state/claude";
          mode = "0700";
        }
      ];
      files = [".claude.json"];
    };

    home.file.".local/bin/claude" = lib.mkIf (!juneOwns) {
      source = config.home.file.".local/bin/claude-direct".source;
    };

    # June's numbered wrappers run this launcher: proxy settings cleared, bypass-permissions default kept, and
    # CLAUDE_CONFIG_DIR left to the wrapper.
    home.file.".local/libexec/june/claude" = lib.mkIf juneOwns {
      source = config.home.file.".local/bin/claude-direct".source;
    };

    home.file.".local/bin/claude-direct".source = lib.getExe (pkgs.self.mkScript {
      name = "claude-direct";
      text =
        # bash
        ''
          unset ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN ANTHROPIC_API_KEY \
            CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_MODEL \
            CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY ENABLE_CLAUDEAI_MCP_SERVERS

          # A June account's one-year token (programs.claude-code.apiKeys) signs it in in place of /login.
          if [[ -n ''${CLAUDE_CONFIG_DIR-} && -s $CLAUDE_CONFIG_DIR/.oauth-token ]]; then
            CLAUDE_CODE_OAUTH_TOKEN=$(tr -d '[:space:]' <"$CLAUDE_CONFIG_DIR/.oauth-token")
            export CLAUDE_CODE_OAUTH_TOKEN
          fi

          ${launchClaude}
        '';
    });
  };
}
