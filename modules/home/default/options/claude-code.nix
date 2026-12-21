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
  options.programs.claude-code.oauthTokens = lib.mkOption {
    type = lib.types.attrsOf lib.types.path;
    default = {};
    example = lib.literalExpression "{ claude1 = ./claude1-oauth-token.age; }";
    description = ''
      Agenix secrets, by June account name, each holding the one-year token `claudeN setup-token` prints. A /login
      sign-in ends at a fixed time however often it is used; this token keeps the account signed in for a year. Each is
      placed as .oauth-token in its account folder, where the launcher exports it as CLAUDE_CODE_OAUTH_TOKEN and June
      reads it for status and quota. Such a session has no claude.ai connectors, artifacts or Remote Control.
    '';
  };

  config = lib.mkIf cfg.enable {
    age.secrets = lib.mkIf juneOwns (lib.mapAttrs' (name: file:
      lib.nameValuePair "claude-oauth-${name}" {
        rekeyFile = file;
        path = "${accountsDir}/${name}/.oauth-token";
      })
    cfg.oauthTokens);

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

          # A June account's one-year token (programs.claude-code.oauthTokens) signs it in in place of /login.
          if [[ -n ''${CLAUDE_CONFIG_DIR-} && -s $CLAUDE_CONFIG_DIR/.oauth-token ]]; then
            CLAUDE_CODE_OAUTH_TOKEN=$(tr -d '[:space:]' <"$CLAUDE_CONFIG_DIR/.oauth-token")
            export CLAUDE_CODE_OAUTH_TOKEN
          fi

          ${launchClaude}
        '';
    });
  };
}
