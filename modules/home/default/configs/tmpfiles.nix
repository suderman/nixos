{
  osConfig,
  config,
  lib,
  ...
}: let
  entries = lib.mkOption {
    type = with lib.types; listOf (either str attrs);
    default = [];
  };
in {
  options.tmpfiles = {
    directories = entries;
    files = entries;
    symlinks = entries;
  };

  config.systemd.user.tmpfiles.rules = osConfig.tmpfiles.lib.mkRules config.tmpfiles {
    prefix = "${config.home.homeDirectory}/";
    defaultUser = config.home.username;
    defaultGroup = "users";
  };
}
