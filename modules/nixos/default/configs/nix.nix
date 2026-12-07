{
  config,
  lib,
  flake,
  ...
}: {
  # Nix Settings
  nix.settings = {
    # Enable flakes and pipes
    experimental-features = ["nix-command" "flakes" "pipe-operators"];

    # 500MB buffer
    download-buffer-size = 500000000;

    # https://bmcgee.ie/posts/2023/12/til-how-to-optimise-substitutions-in-nix/
    http-connections = 128;
    max-substitution-jobs = 128;

    # Deduplicate and optimize nix store
    auto-optimise-store = true;

    # Root and sudo users
    trusted-users = ["root" "@wheel"];

    # Suppress annoying warning
    warn-dirty = false;

    # https://discourse.nixos.org/t/how-to-prevent-flake-from-downloading-registry-at-every-flake-command/32003/3
    flake-registry = "${flake.inputs.flake-registry}/flake-registry.json";

    # Speed up remote builds
    builders-use-substitutes = true;
  };

  nix.sshServe = {
    enable = true;
    keys = let
      identities = flake.lib.identities.at flake;
      users = flake.lib.ls {
        path = flake + /users;
        dirsWith = [identities.current.userPrimaryPublicName];
        asPath = false;
      };
    in
      map builtins.readFile (identities.authorizedKeyFiles users);
  };

  # Automatic garbage collection
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # Add each flake input as a registry
  # To make nix3 commands consistent with the flake
  # bbbscores is a private, Dot-only input, not a fleet registry entry.
  nix.registry = lib.mapAttrs (_: value: {flake = value;}) (builtins.removeAttrs flake.inputs ["bbbscores"]);

  # Map registries to channels
  nix.nixPath = ["nixpkgs=${flake.inputs.nixpkgs}"];

  # Automatically upgrade this system while I sleep
  system.autoUpgrade = {
    enable = lib.mkDefault true;
    dates = "04:00";
    randomizedDelaySec = "45min";
    flake = "github:suderman/nixos#${config.networking.hostName}";
    flags = ["--refresh"];
    allowReboot = lib.mkDefault true;
  };

  # Failing to build manual right now
  documentation.nixos.enable = false;
}
