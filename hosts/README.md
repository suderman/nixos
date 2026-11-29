# NixOS host configurations

Each of these directories is included via
[numtide's blueprint](https://numtide.github.io/blueprint/main/getting-started/folder_structure/)
and available under `flake.nixosConfigurations.*`. NixOS configuration files can
be found in `hosts/<hostname>/configuration.nix` and
host-specific Home Manager configurations can be found in
`hosts/<hostname>/users/<username>.nix` or
`hosts/<hostname>/users/<username>/home-configuration.nix`.

New hosts are added using this flake's default package:

```sh
nixos add host
```

## My current list

- [`kit`](kit/) 2024 FormD T1 desktop 🎮
- [`hub`](hub/) Intel NUC home server 🏚️
- [`lux`](lux/) Intel NUC media server 🎬
- [`pow`](pow/) 2009 Mac Pro (at home) 👟
- [`eve`](eve/) 2009 Mac Pro (at work) 🌒
- [`dot`](dot/) Linode VPS for public web hosting
- [`bot`](bot/) Dell OptiPlex 5080 Micro, June's always-on desktop (joining
  the fleet) 🤖
- [`cog`](cog/) Framework laptop ⚙
- [`wit`](wit/) Thinkpad T480s laptop 💻
- [`sim`](sim/) NixOS test VM
- [`iso`](iso/) Custom NixOS installer ISO 💿
