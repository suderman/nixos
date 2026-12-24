# services.rainbowbear.enable = true;
{
  config,
  lib,
  ...
}: let
  cfg = config.services.rainbowbear;
in {
  options.services.rainbowbear = {
    enable = lib.mkEnableOption "Rainbow Bear Adventures in the browser";

    # The game's checkout fills this in with ./run web publish, so an update
    # needs no rebuild here. Its current link points at the release being served.
    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/rainbowbear";
      description = "Directory holding the published release.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "jon";
      description = "Existing host user that publishes the game.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8062;
      description = "Loopback port for nginx.";
    };

    name = lib.mkOption {
      type = lib.types.str;
      default = "rainbowbear";
      description = "Private Traefik proxy name.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Published again from Git, so no snapshots or backups.
    persist.scratch.directories = [
      {
        directory = cfg.dataDir;
        inherit (cfg) user;
        group = "users";
        mode = "0755";
      }
    ];

    services.nginx.enable = true;
    services.nginx.virtualHosts.${cfg.name} = {
      listen = [
        {
          addr = "127.0.0.1";
          inherit (cfg) port;
        }
      ];
      root = "${cfg.dataDir}/current";
      # Browsers only allow threads to a page isolated by the first two headers.
      # They keep every file, and ask whether it changed before using it.
      extraConfig = ''
        add_header Cross-Origin-Opener-Policy same-origin always;
        add_header Cross-Origin-Embedder-Policy require-corp always;
        add_header Cache-Control no-cache always;
        gzip_static on;
        sendfile on;
      '';
    };

    services.traefik = {
      enable = true;
      proxy.${cfg.name} = "http://127.0.0.1:${toString cfg.port}";
    };
  };
}
