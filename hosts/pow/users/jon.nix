{flake, ...}: {
  imports = [
    flake.homeModules.default
    flake.homeModules.desktop.hyprland
    flake.homeModules.users.jon
  ];
  home.stateVersion = "24.11";

  # Hyprland on AMD desktop
  wayland.windowManager.hyprland = {
    lua.execOnce = ["freetube" "zwift"];
    dynamicCursors.enable = true;
    hyprbars.enable = true;
  };

  programs.zwift.enable = true; # fitness
}
