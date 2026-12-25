{flake, ...}: {
  imports =
    [
      flake.homeModules.default
      flake.homeModules.desktop.hyprland
      flake.homeModules.users.jon
    ]
    ++ flake.lib.ls ./.;
  home.stateVersion = "24.11";

  # Program
  programs.sparrow.enable = true;
  programs.nf.enable = true;
  programs.buzz.enable = true;
  programs.herdr.enable = true;
  # cog shows kit's agents beside its own.
  services.herdr.machines = ["kit"];

  # Gaming
  programs.steam.enable = true;
  programs.dolphin-emu.enable = true;
  programs.prismlauncher.enable = true;
  services.wivrn.enable = true; # VR streamed to the Quest
  programs.zwift.enable = true; # fitness

  # Agents
  programs.agents.enable = true;
  programs.antigravity-cli.enable = true;
  programs.claude-code.enable = true;
  programs.codex.enable = true;
  programs.opencode.enable = true;
  programs.pi-coding-agent.enable = true;
  programs.mmx-cli.enable = true;

  # June runs AUTO Org headings tagged with this host, and her desktop client is on Alt.
  programs.june.dispatch.enable = true;
  programs.june.host.enable = true;
  programs.june.accounts.enable = true;
  programs.june.desktop.enable = true;

  # User services
  services.handy.enable = true;
  services.syncthing.enable = true;

  # Music
  services.mpd.enable = true;
  programs.ncmpcpp.enable = true; # old client
  programs.rmpc.enable = true; # new client
  programs.projectm.enable = true; # visualizer

  # Email, calendars, contacts
  accounts.enable = true;
  accounts.persist = "scratch"; # kit keeps the snapshotted copy
}
