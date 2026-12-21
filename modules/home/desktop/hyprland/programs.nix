# Programs and packages required by my Hyprland
{pkgs, ...}: {
  # Check modules directory for extra configuration
  programs = {
    bluetuith.enable = true; # bluetooth tui
    cava.enable = true; # audio visualizer
  };

  # Add these to my path
  home.packages = with pkgs; [
    brightnessctl
    wdisplays # ad hoc output layout

    unstable.wiremix # sound control
    font-awesome # icon font
    jetbrains-mono # mono font

    nemo-with-extensions # file manager gui
    junction # browser chooser

    # quickemu # virtual machines
  ];

  # Open folders with Thunar (enabled in the NixOS Hyprland module).
  # Persisted bind-mounted folders report inode/mount-point.
  xdg.mimeApps.defaultApplications = {
    "inode/directory" = ["thunar.desktop"];
    "inode/mount-point" = ["thunar.desktop"];
  };
}
