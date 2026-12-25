{
  config,
  flake,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./disk-configuration.nix
    flake.nixosModules.default
  ];
  system.stateVersion = "24.11";

  # Boot with newfangled systemd-boot
  boot.loader = {
    systemd-boot.enable = true;
    systemd-boot.consoleMode = "max";
    efi.canTouchEfiVariables = true;
  };

  # Always at home in my laundry room
  networking.domain = "home";

  # Keep local LAN traffic off Tailscale.
  services.tailscale.preferLocalRoute = "10.1.0.0/16";

  # The RAID enclosure owns member health; monitor its logical device only.
  services.storage-health = {
    enable = true;
    volumes = {
      boot = {};
      main = {};
      data = {
        mounts = ["/mnt/data" "/data" "/home/jon/data"];
        services = ["docker-backblaze.service" "docker-immich-server.service"];
      };
      pool = {
        # The USB enclosure appears late, and its Btrfs mount takes about 31 seconds.
        startupGraceSec = 60;
        mountTimeoutSec = 120;
        mounts = ["/mnt/pool" "/media"];
        services = ["docker-backblaze.service" "samba-smbd.service" "nfs-server.service"];
      };
    };
  };

  fileSystems."/home/jon/data" = {
    device = "/mnt/data/storage";
    fsType = "none";
    depends = ["/mnt/data"];
    options = [
      "bind"
      "noauto"
      "nofail"
      "x-systemd.automount"
      "x-systemd.idle-timeout=5m"
      "x-gvfs-trash"
    ];
  };

  # Let jon write the top of ~/data; Immich and Backblaze keep their subdirectories.
  tmpfiles.directories = [
    {
      target = "/mnt/data/storage";
      mode = 755;
      user = "jon";
      group = "users";
    }
  ];

  # Snapshots and backups
  services.btrbk.volumes = {
    "/mnt/main" = [
      "ssh://pow/mnt/pool/backups/${config.networking.hostName}"
      "ssh://eve/mnt/pool/backups/${config.networking.hostName}"
    ];
    "/mnt/data" = [
      "ssh://pow/mnt/pool/backups/${config.networking.hostName}"
      "ssh://eve/mnt/pool/backups/${config.networking.hostName}"
    ];
    "/mnt/pool" = ["ssh://pow/mnt/pool/backups/${config.networking.hostName}"];
  };

  # Send everything to backblaze
  services.backblaze = {
    enable = true;
    driveD = "/mnt/main/storage/home";
    driveE = "/mnt/main/storage/var/lib";
    driveF = "/mnt/data/storage";
    driveG = "/mnt/pool/storage";
    coverageDir = "${config.services.backblaze.driveF}/backblaze-coverage";
  };

  # Services
  services.prometheus.enable = true;
  services.jellyfin.enable = true;
  services.plex.enable = true;
  services.arr.enable = true;

  # Commissioning and operations: docs/ytdl-sub.org.
  services.ytdl-sub = {
    enable = true;
    # Tangled from subscriptions.org beside it; Syncthing delivers it to Lux.
    subscriptionsFile = "/home/jon/profile/apps/ytdl-sub/subscriptions.yaml";
  };

  services.immich = {
    enable = true;
    photosDir = "/data/photos/immich";
    externalDir = "/data/photos/collections";
    # Let's Encrypt name, for clients that do not trust the custom CA
    alias = "immich.suderman.org";
  };

  services.samba = {
    enable = true;
    openFirewall = true;
    settings.media = {
      path = "/media";
      browseable = "yes";
      "read only" = "no";
      "guest ok" = "no";
      comment = "Media";
    };
  };

  services.nfs.server = {
    enable = true;
    exports = "/media *(rw,fsid=1,insecure,no_subtree_check)";
  };
}
