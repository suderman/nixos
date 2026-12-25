{pkgs, ...}: {
  # Enable wallpaper service
  services.awww.enable = true;

  # Persist last wallpaper path
  persist.storage.directories = [".cache/awww"];

  # Set a wallpaper (random if none specified)
  home.packages = [
    (pkgs.self.mkScript {
      name = "wallpaper";
      path = [pkgs.findutils];
      text =
        # bash
        ''
          image="''${1:-$(find "$HOME/profile/wallpapers/desktop" -type f | shuf -n 1)}"
          awww img --transition-type=any --transition-duration=1 "$image"
        '';
    })
  ];

  wayland.windowManager.hyprland.lua.features.awww =
    # lua
    ''
      util.exec("SUPER + ALT + SHIFT + P", "wallpaper")

      hl.layer_rule({
        name = "awww-fade",
        match = { namespace = "^awww-daemon$" },
        animation = "fade",
      })
    '';
  # Select specific wallpaper in Yazi
  programs.yazi.settings.opener.wallpaper = [
    {
      run = ''wallpaper "$@"'';
      desc = "Set wallpaper";
      block = false;
      orphan = true;
      for = "unix";
    }
  ];
}
