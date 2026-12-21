{
  config,
  lib,
  pkgs,
  ...
}: {
  # Retain the retired fleet and Desktop homes for rollback.
  persist.storage.directories = [
    ".local/share/hermes"
    ".local/share/hermes-desktop"
  ];

  # Agent runtime files: kept across reboots, but not synced, snapshotted, or
  # in Git. project-org-tasks points agents here instead of ~/org.
  persist.scratch.directories = [".local/state/org-work"];

  # Preload OpenCode with my API keys
  programs.opencode.apiKeys = ./apikeys-env.age;

  # Preload mmx-cli with my API keys
  programs.mmx-cli.apiKeys = ./apikeys-env.age;

  # Preload pi with my API keys.
  programs.pi-coding-agent.apiKeys = ./apikeys-env.age;

  programs.hermes.apiKeys = ./apikeys-env.age;

  # One-year Claude tokens for June's accounts, where a host has them (programs.june.accounts.enable). Renew yearly:
  # claudeN setup-token, then age -R secrets/id_age.pub -o modules/home/users/jon/claudeN-oauth-token.age, rekey, deploy.
  programs.claude-code.oauthTokens = {
    claude1 = ./claude1-oauth-token.age;
    claude2 = ./claude2-oauth-token.age;
  };

  # June's client everywhere, her daemon on bot, and her own files kept with my Org files.
  programs.june = {
    enable = true;
    daemonHost = "bot";
    # My checkout runs in place of the pinned package wherever it is cloned.
    source = "${config.xdg.userDirs.extraConfig.SOURCE}/suderman/june";
    dataDir = "${config.xdg.userDirs.extraConfig.ORG}/june";
  };

  # Self-hosted webapps running from my kit desktop
  xdg = lib.optionalAttrs config.desktop.enable {
    desktopEntries = config.lib.chromium.mkWebApp {
      name = "OpenCode";
      url = "https://opencode-jon.kit";
      icon =
        pkgs.writeText "icon.svg"
        # html
        ''
          <svg width='300' height='300' viewBox='0 0 300 300' fill='none' xmlns='http://www.w3.org/2000/svg'><g transform='translate(30, 0)'><g clip-path='url(#clip0_1401_86283)'><mask id='mask0_1401_86283' style='mask-type:luminance' maskUnits='userSpaceOnUse' x='0' y='0' width='240' height='300'><path d='M240 0H0V300H240V0Z' fill='white'/></mask><g mask='url(#mask0_1401_86283)'><path d='M180 240H60V120H180V240Z' fill='#4B4646'/><path d='M180 60H60V240H180V60ZM240 300H0V0H240V300Z' fill='#F1ECEC'/></g></g></g><defs><clipPath id='clip0_1401_86283'><rect width='240' height='300' fill='white'/></clipPath></defs></svg>
        '';
    };
  };
}
