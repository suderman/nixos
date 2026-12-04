{
  lib,
  flake,
  osConfig,
  ...
}: {
  imports = [
    flake.homeModules.default
    flake.homeModules.desktop.hyprland
    flake.homeModules.users.june
  ];

  wayland.windowManager.hyprland.lua = {
    monitors = [
      {
        output = "HDMI-A-2"; # UGREEN dummy plug
        mode = "1920x1080@60";
      }
      {
        output = "HDMI-A-1"; # LESOWN touchscreen
        mode = "1024x600@59.82";
        position = "1920x0";
      }
    ];
    features.bot-displays =
      # lua
      ''
        for workspace = 1, 9 do
          hl.workspace_rule({ workspace = tostring(workspace), monitor = "HDMI-A-2", default = workspace == 1 })
        end
        hl.workspace_rule({ workspace = "name:kiosk", monitor = "HDMI-A-1", default = true })
        hl.device({ name = "tenizo-tenizo_r7series_tc", output = "HDMI-A-1" })
      '';
  };

  # Reached remotely and always on: never lock or blank the screen.
  services.hypridle.enable = lib.mkForce false;

  # Browser fallback for devices without Moonlight
  services.wayvnc = {
    enable = true;
    output = "HDMI-A-2";
  };

  programs.chromium = {
    agentDefault = true;
    # Use Jon's extension list with June's own browser profiles.
    externalExtensions = osConfig.home-manager.users.jon.programs.chromium.externalExtensions;
  };

  # Jon's mail, calendars, and contacts, for drafting only (jon on bot has none)
  accounts.enable = true;
  accounts.persist = "scratch";

  # Jon's org, media, and profile folders. The data disk supplies ~/media as a
  # bind mount, not main-disk impermanence scratch.
  services.syncthing.enable = true;
  home.directories.MEDIA.persist = lib.mkForce null;

  # Workers, each harness logged in by Jon on this desktop
  programs.agents.enable = true;
  programs.antigravity-cli.enable = true;
  programs.claude-code.enable = true;
  programs.codex.enable = true;
  programs.opencode.enable = true;
  programs.pi-coding-agent.enable = true;
  programs.herdr.enable = true;
  programs.june.accounts.enable = true;

  # Her dispatcher runs AUTO headings for bot here, and the host runner links
  # this host to her daemon on kit with the token from `june device add bot`,
  # kept across the root reset as the desktop module keeps its own.
  programs.june.dispatch.enable = true;
  programs.june.host.enable = true;
  persist.storage.directories = [
    {
      directory = ".local/state/june-desktop";
      mode = "0700";
    }
  ];

  # Her daemon, installed ahead of the move from kit but not started while kit's
  # still runs there with Telegram. At cutover: drop this WantedBy override,
  # enable telegram and remote, and point daemonHost here.
  programs.june = {
    daemon.enable = true;
    apiKeys = ../../kit/users/jon/june-env.age;
  };
  systemd.user.services.june.Install.WantedBy = lib.mkForce [];
}
