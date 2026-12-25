{flake, ...}: {
  imports = [
    flake.homeModules.default
    flake.homeModules.desktop.plasma
    flake.homeModules.users.jon
  ];
  home.stateVersion = "24.11";
}
