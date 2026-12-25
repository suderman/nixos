# services.mysql.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.mysql;
  admins = config.users.groups.wheel.members ++ ["root"];
  inherit (lib) mkIf;
in {
  config = mkIf cfg.enable {
    services.mysql = {
      user = "mysql";
      group = "mysql";

      package = lib.mkDefault pkgs.mysql80;
      ensureUsers =
        map (
          name: {
            inherit name;
            ensurePermissions = {
              "*.*" = "ALL PRIVILEGES";
            };
          }
        )
        admins;
    };

    # Persist data between reboots; btrbk snapshots it with the rest of storage
    persist.storage.directories = [cfg.dataDir];
  };
}
