{pkgs, ...}: {
  home.packages = with pkgs; [
    audacity
    inkscape-with-extensions
  ];

  programs.gimp.enable = true;
}
