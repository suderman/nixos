{flake, ...}: {
  imports = [
    flake.homeModules.default
    # Shared modules refer to Stylix options even on unthemed hosts.
    flake.inputs.stylix.homeModules.stylix
  ];
  home.stateVersion = "24.11";
  stylix.overlays.enable = false; # Home Manager uses the system package set.

  # Keep shared account options and SSH, without workstation and dev tools.
  disabledModules = [
    ../../../modules/home/default/configs/neovim.nix
    ../../../modules/home/default/configs/nix-index.nix
    ../../../modules/home/default/configs/nix-search-cli.nix
    ../../../modules/home/default/configs/programs.nix
  ];
}
