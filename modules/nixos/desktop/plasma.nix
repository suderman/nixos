{
  pkgs,
  flake,
  ...
}: {
  imports = [flake.nixosModules.desktop.default];

  services = {
    desktopManager.plasma6.enable = true;
    displayManager.sddm = {
      enable = true;
      wayland.enable = true;
    };
    libinput.enable = true; # enable touchpad support
    geoclue2.enable = true;
  };

  # Stock Breeze look and Plasma's own settings, not the Stylix theme
  stylix.autoEnable = false;
  stylix.cursor = {
    name = "breeze_cursors";
    package = pkgs.kdePackages.breeze;
    size = 24;
  };

  # Electron apps run natively on Wayland instead of through XWayland
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # User icons and SDDM's last-used user and session
  persist.storage.directories = ["/var/lib/AccountsService"];
  persist.scratch.directories = ["/var/lib/sddm"];
}
