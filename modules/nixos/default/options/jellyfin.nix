# -- modified module --
# services.jellyfin.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.jellyfin;
  inherit (lib) mkIf mkOption types;
in {
  options.services.jellyfin = {
    name = mkOption {
      type = types.str;
      default = "jellyfin";
    };
    port = mkOption {
      type = types.port;
      default = 8096;
    };
  };

  config = mkIf cfg.enable {
    services.jellyfin = {
      # Jellyfin 12 migrates the database on first start; back up /var/lib/jellyfin first
      package = pkgs.unstable.jellyfin;
      user = "jellyfin";
      group = "media";
      openFirewall = true;
    };

    users.groups.media.members = [config.services.jellyfin.user];

    services.traefik = {
      enable = true;
      proxy.${cfg.name} = "http://127.0.0.1:${toString cfg.port}";
    };

    # Persist data between reboots
    persist.storage.directories = ["/var/lib/jellyfin"];
  };
}
