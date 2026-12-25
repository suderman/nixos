{flake, ...}: {
  imports = [
    ./hardware-configuration.nix
    ./disk-configuration.nix
    flake.nixosModules.default
  ];
  system.stateVersion = "24.11";
  networking.domain = "home";
}
