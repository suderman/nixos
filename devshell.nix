{
  pkgs,
  perSystem,
  flake,
  ...
}:
perSystem.devshell.mkShell {
  devshell.name = "suderman/nixos";

  env = [
    {
      name = "DERIVATION_INDEX";
      value = toString flake.derivationIndex;
    }
  ];

  commands = [
    {
      category = "development";
      name = "nixos";
      help = "Deploy hosts and generate files";
      package = perSystem.self.default;
    }
    {
      category = "development";
      name = "agenix";
      help = "Manage secrets and identity";
      package = perSystem.self.agenix;
    }
    {
      category = "development";
      name = "browse";
      help = "Browse flake";
      command = "nix-inspect --path .";
    }
    {
      category = "development";
      name = "cachix-push";
      help = "Push devshell to binary cache";
      command =
        # bash
        ''
          sys=$(nix eval --raw --impure --expr builtins.currentSystem)
          out=$(nix build --no-link --print-out-paths ".#devShells.''${sys}.default")
          nix path-info -r "$out" | cachix push suderman
        '';
    }
  ];

  packages = [
    pkgs.age
    pkgs.cachix
    pkgs.git
    pkgs.nix-inspect
    pkgs.openssl
    (pkgs.python3.withPackages (ps: [ps.cryptography]))
    perSystem.self.agenix
    perSystem.self.default
    perSystem.self.derive
    perSystem.self.formatter
    perSystem.self.ipaddr
    perSystem.self.sshed
  ];
}
