{
  description = "NixOS system configuration & dotfiles";

  inputs = {
    # Nix Packages
    # <https://search.nixos.org/packages>
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Remove with the 26.11 upgrade. The rollback needs its ntfy database reader.
    nixpkgs-ntfy.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Home Manager
    # <https://mipmip.github.io/home-manager-option-search>
    home-manager.url = "github:nix-community/home-manager/release-26.05"; # github:nix-community/home-manager
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # System-wide colorscheming & typography
    # <https://github.com/nix-community/stylix>
    stylix.url = "github:nix-community/stylix/release-26.05"; # github:nix-community/stylix
    stylix.inputs.nixpkgs.follows = "nixpkgs";

    # Nix Index Database
    # <https://github.com/nix-community/nix-index-database>
    nix-index-database.url = "github:Mic92/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    # Nix Flake Registry
    # <https://github.com/nixos/flake-registry>
    flake-registry.url = "github:NixOS/flake-registry";
    flake-registry.flake = false;

    # NixOS profiles for different hardware
    # <https://github.com/NixOS/nixos-hardware>
    hardware.url = "github:NixOS/nixos-hardware";

    # Persist state
    # <https://github.com/nix-community/impermanence>
    impermanence.url = "github:nix-community/impermanence";

    # NixOS secrets
    # <https://github.com/ryantm/agenix>
    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs";
    # <https://github.com/oddlama/agenix-rekey>
    agenix-rekey.url = "github:oddlama/agenix-rekey";
    agenix-rekey.inputs.nixpkgs.follows = "nixpkgs";

    # Declarative disk partitioning
    # <https://github.com/nix-community/disko>
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    # Map folder structure to flake outputs
    # <https://github.com/numtide/blueprint>
    blueprint.url = "github:numtide/blueprint";
    blueprint.inputs.nixpkgs.follows = "nixpkgs";

    # Code formatting
    # <https://github.com/numtide/treefmt-nix>
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    # Developer environments
    # <https://github.com/numtide/devshell>
    devshell.url = "github:numtide/devshell";
    devshell.inputs.nixpkgs.follows = "nixpkgs";

    # Nix User Repository
    # <https://nur.nix-community.org>
    nur.url = "github:nix-community/NUR";

    # Declarative flatpak manager
    # <https://github.com/gmodena/nix-flatpak>
    nix-flatpak.url = "github:gmodena/nix-flatpak";

    # Hyprland
    # <https://wiki.hypr.land/Nix/>
    hyprland.url = "github:hyprwm/Hyprland/v0.57.2";
    # <https://github.com/hyprwm/hyprland-plugins>
    hyprland-plugins.url = "github:hyprwm/hyprland-plugins/v0.57.0";
    hyprland-plugins.inputs.hyprland.follows = "hyprland";
    # <https://github.com/VirtCode/hypr-dynamic-cursors>
    hypr-dynamic-cursors.url = "github:VirtCode/hypr-dynamic-cursors";
    hypr-dynamic-cursors.inputs.hyprland.follows = "hyprland";

    # Boom Boom Baby high scores
    bbbscores.url = "github:suderman/bbbscores";
    bbbscores.inputs.nixpkgs.follows = "nixpkgs";

    # nonfiction studios
    # <https://github.com/nonfiction/nf>
    nf.url = "github:nonfiction/nf";

    # Neovim flake
    # <https://github.com/suderman/neovim>
    neovim.url = "github:suderman/neovim";

    # Emacs flake
    # <https://github.com/suderman/emacs>
    emacs.url = "github:suderman/emacs";
    emacs.inputs.nixpkgs.follows = "nixpkgs-unstable";

    # Shared editor and multiplexer navigation
    edger.url = "github:suderman/edger";
    edger.flake = false;

    # Manually tracked release pins
    # <https://github.com/suderman/pins>
    pins.url = "github:suderman/pins";
    pins.inputs.nixpkgs.follows = "nixpkgs";

    # Coding agent packages
    # <https://github.com/numtide/llm-agents.nix>
    llm-agents.url = "github:numtide/llm-agents.nix";

    # Jon's declared harness config, read here only for Pi's theme template; June deploys it
    # <https://github.com/suderman/agents>
    agents.url = "github:suderman/agents";
    agents.flake = false;

    # Recall capture and archive CLI.
    recall.url = "github:suderman/recall/main";

    # June personal assistant
    # <https://github.com/suderman/june>
    june.url = "github:suderman/june";
    june.inputs.nixpkgs.follows = "nixpkgs";

    # Herdr Core and desktop app
    # <https://github.com/kevinpita/herdr-nix>
    herdr-nix.url = "github:kevinpita/herdr-nix";

    # Buzz desktop client
    # <https://github.com/mulatta/buzz.nix>
    buzz.url = "github:mulatta/buzz.nix";
  };

  outputs = inputs: let
    inherit (inputs.nixpkgs) lib;
    flake = inputs.self;
    blueprint = inputs.blueprint {
      inherit inputs;
      nixpkgs.config = {
        allowUnfree = true;
        nvidia.acceptLicense = true;
        permittedInsecurePackages = ["pnpm-9.15.9"]; # prettier depends on insecure pnpm_9
      };
    };
  in {
    # Blueprint automatically maps: devshells, hosts, lib, modules, packages
    inherit
      (blueprint)
      devShells
      formatter
      lib
      nixosConfigurations
      ;

    # Packages and checks (without helper packages)
    packages =
      lib.mapAttrs (
        system: packages:
          flake.lib.removeHelperPackages packages
          // lib.optionalAttrs (inputs.herdr-nix.packages ? ${system}) {
            inherit (inputs.herdr-nix.packages.${system}) herdr-core;
            herdr-app = inputs.herdr-nix.packages.${system}.herdr;
          }
      )
      blueprint.packages;
    checks =
      lib.mapAttrs (
        system: checks: flake.lib.removeHelperChecks (blueprint.packages.${system} or {}) checks
      )
      blueprint.checks;

    # Map additional folders to custom outputs
    inherit
      (flake.lib)
      agenix-rekey
      homeModules
      networking
      nixosModules
      users
      ;

    # Derive Seeds (BIP-85) > 32-bytes hex > Index Number:
    derivationIndex = 1;
  };
}
