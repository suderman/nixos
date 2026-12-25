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
    flake.nixosModules.hardware.rtx-4070-ti-super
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

  # Always at home in my office
  networking.domain = "home";

  # Back up hub's home subnet route without routing local LAN traffic through it.
  services.tailscale = {
    preferLocalRoute = "10.1.0.0/16";
    extraSetFlags = ["--advertise-routes=10.1.0.0/16"];
  };

  # Allow powerkey to be intercepted, but still poweroff for longpress
  services.logind.settings.Login = {
    HandlePowerKey = "ignore";
    HandlePowerKeyLongPress = "poweroff";
  };

  # Snapshots and backups
  services.btrbk.volumes = with config.networking; {
    "/mnt/main" = [
      "ssh://pow/mnt/pool/backups/${hostName}"
      "ssh://eve/mnt/pool/backups/${hostName}"
    ];
    "/mnt/data" = ["ssh://pow/mnt/pool/backups/${hostName}"];
  };

  # Oct 3, 2026: protect every secondary filesystem, not only disposable games.
  services.storage-health = {
    enable = true;
    desktopUser = "jon";
    volumes = {
      boot = {};
      main = {};
      data = {
        mounts = ["/mnt/data" "/data" "/home/jon/data"];
        services = ["ollama.service"];
      };
      game.mounts = ["/mnt/game" "/game"];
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

  # Share the existing Hyprland desktop over LAN/Tailscale.
  services.sunshine = {
    enable = true;
    settings.encoder = "nvenc";
    laptopProfiles = {
      normal = lib.getAttrs ["output" "mode" "scale"] (builtins.head config.home-manager.users.jon.wayland.windowManager.hyprland.lua.monitors);
      # Use an advertised 16:9 mode until physical 3:2 support is resolved.
      streaming = {
        mode = "2560x1440@60Hz";
        scale = "1.25";
      };
    };
  };

  # Enable ollama server
  services.ollama = {
    enable = true;
    host = "0.0.0.0";
    openFirewall = true; # allow network access
    package = pkgs.unstable.ollama-cuda; # gpu power
    modelsDir = "/data/models/ollama"; # model storage on separate disk
  };
  # /mnt/data unmounts when idle. Requiring it stopped Ollama each time, with nothing
  # to start it again. storage-health still stops it when the disk fails.
  systemd.services.ollama.unitConfig = {
    RequiresMountsFor = lib.mkForce [];
    WantsMountsFor = ["/data"];
  };

  # Models can be downloaded again, and btrbk only snapshots /mnt/data/storage.
  systemd.tmpfiles.rules = ["v /mnt/data/scratch 0755 root root - -"]; # create the subvolume
  services.comfyui = {
    enable = true;
    modelsDir = "/mnt/data/scratch/models/comfyui";
  };
  services.mirli = {
    enable = true;
    modelsDir = "/mnt/data/scratch/models/mirli";
  };

  # Disabled while fpdf2 fails its PDF image comparison test.
  services.open-webui.enable = false;

  services.nojoin = {
    enable = true;
    settings = {
      openai_model = "gpt-6.1-terra";
      openai_live_model = "gpt-6-luna";
      enable_meeting_edge = true;
    };
  };

  # https://rainbowbear.kit, updated by ./run web publish in ~/src/suderman/rba
  services.rainbowbear.enable = true;

  services.mysql = {
    enable = true;
    package = pkgs.mariadb;
  };

  services.attic.enable = true;

  # Garmin fenix 6 pro
  hardware.garmin.deviceId = "091e:4cda";

  # Dynastream ANT USB-m stick for ANT+ sensors
  services.udev.extraRules = ''
    SUBSYSTEM=="usb", ATTRS{idVendor}=="0fcf", ATTRS{idProduct}=="1009", RUN+="${pkgs.kmod}/sbin/modprobe usbserial vendor=0x0fcf product=0x1009", MODE="0666", OWNER="root", GROUP="root"
  '';

  # GPU HDMI audio and the onboard ALC4082 (USB), whose SPDIF sink stays awake
  services.pipewire.wireplumber.extraConfig."51-kit-audio"."monitor.alsa.rules" = [
    {
      matches = [{"device.name" = "alsa_card.pci-0000_01_00.1";}];
      actions.update-props."device.profile" = "output:hdmi-stereo";
    }
    {
      matches = [{"device.name" = "alsa_card.usb-Generic_USB_Audio-00";}];
      actions.update-props."device.profile" = "HiFi";
    }
    {
      matches = [{"node.name" = "alsa_output.usb-Generic_USB_Audio-00.HiFi__SPDIF__sink";}];
      actions.update-props."session.suspend-timeout-seconds" = 0;
    }
  ];

  # Printer/scanner
  services.printing = {
    enable = true;
    browsing = true;
    drivers = [pkgs.hplipWithPlugin];
  };

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  hardware.sane = {
    enable = true;
    extraBackends = [pkgs.hplipWithPlugin];
  };

  services.usbmuxd.enable = true;

  environment.systemPackages = with pkgs; [
    libimobiledevice
    ifuse

    hplipWithPlugin
    system-config-printer
    sane-backends
    simple-scan
  ];
}
