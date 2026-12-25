# NixOS & Home Manager modules

Module ownership, placement, and authoring rules live in
[docs/conventions.org](../docs/conventions.org). This document describes the
repository's extended options.

Regular hosts import `flake.nixosModules.default`. Each Home Manager profile
imports `flake.homeModules.default`. Pin `system.stateVersion` in each host's
configuration and `home.stateVersion` in each user's host-specific profile.

## Extended options

### `config.persist`

The `persist` option is a wrapper for `environment.persistence` and available
for both
[NixOS](./nixos/default/configs/impermanence.nix)
and
[home-manager](./home/default/configs/impermanence.nix)
modules. Examples:

```nix
# "storage" persists reboots and has snapshots + backups
config.persist.storage.directories = [
  "/var/lib/nixos"
  {
    directory = "/var/lib/colord";
    user = "colord";
    group = "colord";
    mode = "u=rwx,g=rx,o=";
  }
];

config.persist.storage.files = [
  "/etc/machine-id"
  {
    file = "/var/keys/secret_file";
    parentDirectory = { mode = "u=rwx,g=,o="; };
  }
];

# "scratch" persists reboots without snapshots or backups
config.persist.scratch.directories = ["/var/log"];
config.persist.scratch.files = ["/opt/persist-without-backups.txt"];
```

### `config.tmpfiles`

The `tmpfiles` option is a wrapper for `systemd.tmpfiles.rules` and available
for both
[NixOS](./nixos/default/configs/tmpfiles.nix)
and
[home-manager](./home/default/configs/tmpfiles.nix)
modules. Examples:

```nix
# nixos
config.tmpfiles.directories = [
  "/etc/ensure-this-dir-exists"
  {
    target = "/etc/my-copied-dir";
    source = "/mnt/example/original-dir";
    user = "someuser";
    group = "somegroup";
    mode = 775;
  }
];

# home-manager (relative to home dir, assumes user/group)
config.tmpfiles.directories = [
  ".mydir"
  {
    target = ".local/share/example-dir";
    source = "/mnt/example/original-dir";
    mode = 700;
  }
];

# nixos
config.tmpfiles.files = [
  {
    target = "/etc/my-copied-file.txt";
    source = "/mnt/example/original-file.txt";
    user = "jon";
    group = "users";
    mode = 775;
  }
  {
    target = "/etc/my-created-file.txt";
    text = "Hello world!";
    user = "jon";
    group = "users";
    mode = 775;
  }
];

# home-manager
config.tmpfiles.files = [
  ".config/example-file.yaml"
];


# nixos / home-manager
config.tmpfiles.symlinks = [
  {
    target = "/tmp/my-symlink.txt";
    source = "/mnt/example/my-real-file.txt";
  }
];
```

### `config.networking`

The `networking` option was included in
[home-manager](./home/default/configs/networking.nix)
and extended in
[NixOS](./nixos/default/configs/networking.nix)
with the following options:

```nix
# All hostnames this host can be reached at
config.networking.hostNames = ["kit" "kit.home" "kit.tail"];

# Primary IP address this host can be reached at
config.networking.address = "10.1.0.6";

# All IP addresses this host can be reached at
config.networking.addresses = ["127.0.0.1" "10.1.0.6" "100.67.76.42"];
```

### `config.home`

Home Manager defines [user directories](./home/default/configs/storage.nix)
and [local copies, UIDs and port offsets](./home/default/configs/home.nix).

```nix
# Rename and create custom XDG user directories (optionally persisted)
config.home.directories.DOCUMENTS = {
  path = "Documents"; # relative to user home directory
  persist = "storage"; # set to "storage", "scratch" or null
  sync = true; # add folder to syncthing
  enable = true;
};

# Keep writable copies in ~/.local/store until the next activation
config.home.localStorePath = [
  ".config/rofi/config.rasi"
  ".config/waybar/config"
  ".config/waybar/style.css"
];

# UID from the NixOS user account
config.home.uid = 1000;

# Calculated offset added to ports (uid - 1000)
config.home.portOffset = 0;
```

### `config.services.btrbk`

The `services.btrbk` module has been extended in
[NixOS](./nixos/default/options/btrbk.nix)
with a new `volumes` option that declares which mounts get snapshots (subvolume
`storage`) and an option list of targets for backups:

```nix
services.btrbk.volumes = with config.networking; {
  "/mnt/main" = ["ssh://pow/mnt/pool/backups/${hostName}" "ssh://eve/mnt/pool/backups/${hostName}"];
  "/mnt/data" = ["ssh://pow/mnt/pool/backups/${hostName}"];
  "/mnt/game" = []; # no backups, just local snapshots
};
```
