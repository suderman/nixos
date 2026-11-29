{
  lib,
  flake,
  ...
}: {
  imports = [
    flake.homeModules.default
    flake.homeModules.desktop.hyprland
    flake.homeModules.users.june
  ];

  # A small desktop on the dummy plug, whichever port it is in, fits in a
  # window on Jon's screen.
  wayland.windowManager.hyprland.lua.monitors = [
    {
      output = "";
      mode = "1920x1080@60";
      position = "0x0";
      scale = "1";
    }
  ];

  # Reached remotely and always on: never lock or blank the screen.
  services.hypridle.enable = lib.mkForce false;

  # Browser fallback for devices without Moonlight
  services.wayvnc.enable = true;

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

  # Her daemon, installed ahead of the move from kit but not started while kit's
  # still runs there with Telegram. At cutover: drop this WantedBy override,
  # enable telegram and remote, and point daemonHost here.
  programs.june = {
    daemon.enable = true;
    apiKeys = ../../kit/users/jon/june-env.age;
  };
  systemd.user.services.june.Install.WantedBy = lib.mkForce [];
}
