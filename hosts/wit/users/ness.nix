{flake, ...}: {
  imports = [
    flake.homeModules.default
    flake.homeModules.desktop.plasma
    flake.homeModules.users.ness
  ];
  home.stateVersion = "24.11";
}
