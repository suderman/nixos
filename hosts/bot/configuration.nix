{
  config,
  lib,
  pkgs,
  flake,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ./disk-configuration.nix
    flake.nixosModules.default
    flake.nixosModules.desktop.hyprland
  ];
  system.stateVersion = "24.11";

  # Boot with newfangled systemd-boot
  boot.loader = {
    systemd-boot.enable = true;
    systemd-boot.consoleMode = "max";
    efi.canTouchEfiVariables = true;
  };

  # June's always-on computer, wired at home
  networking.domain = "home";
  services.tailscale.preferLocalRoute = "10.1.0.0/16";

  # Her desktop, in my account, starts at boot without waiting for a password.
  services.displayManager = {
    defaultSession = "hyprland";
    autoLogin = {
      enable = true;
      user = "jon";
    };
  };

  # Intel UHD 630 hardware encoding
  hardware.graphics.extraPackages = [pkgs.intel-media-driver];

  # Moonlight is the way in; noVNC (https://vnc.bot) is the browser fallback.
  services.sunshine = {
    enable = true;
    # Keep the desktop at a fixed size. Phone prep resizes the first output,
    # which can be the touchscreen instead of the dummy plug.
    applications.apps = lib.mkForce [{name = "Desktop";}];
    settings = {
      output_name = "HDMI-A-2";
      encoder = "vaapi";
      # hevc_vaapi aborts Sunshine (FFmpeg hw_base_encode_pick_next) about a
      # second into every stream; H.264 streams fine, so offer only that.
      hevc_mode = 1;
    };
  };

  # Jon's June remote interface.
  services.traefik.proxy.june = "http://127.0.0.1:7347";

  # Jon's Forgejo, moved here from kit on 2026-12-09, with a daily dump that
  # btrbk carries to pow and eve with the rest of /mnt/main.
  services.forgejo = {
    enable = true;
    name = "git";
    dump = {
      enable = true;
      type = "tar.zst";
      age = "14d";
    };
  };

  # Snapshots and backups
  services.btrbk.volumes = {
    "/mnt/main" = [
      "ssh://pow/mnt/pool/backups/${config.networking.hostName}"
      "ssh://eve/mnt/pool/backups/${config.networking.hostName}"
    ];
    "/mnt/data" = ["ssh://pow/mnt/pool/backups/${config.networking.hostName}"];
  };

  # The SATA data disk is optional: the NVMe boots and runs bot without it.
  services.storage-health = {
    enable = true;
    volumes = {
      boot = {};
      main = {};
      data.mounts = ["/mnt/data" "/data" "/home/jon/data" "/home/jon/media"];
    };
  };

  # ~/data is snapshotted and backed up; ~/media, a Syncthing copy of Jon's
  # backed-up media, sits in the data disk's scratch subvolume without either.
  fileSystems = let
    bind = device: {
      inherit device;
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
  in {
    "/home/jon/data" = bind "/mnt/data/storage";
    "/home/jon/media" = bind "/mnt/data/scratch/media";
  };

  # I own the top of ~/data and ~/media
  tmpfiles.directories = [
    {
      target = "/mnt/data/storage";
      mode = 755;
      user = "jon";
      group = "users";
    }
    {
      target = "/mnt/data/scratch/media";
      mode = 755;
      user = "jon";
      group = "users";
    }
  ];
}
