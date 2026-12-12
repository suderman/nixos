# programs.blender.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.blender;
in {
  options.programs.blender = {
    enable = lib.options.mkEnableOption "Blender";
    package = lib.mkPackageOption pkgs "blender" {
      example = "pkgs.pkgsCuda.blender";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [cfg.package];

    # Preferences, startup file, add-ons, extensions and per-version scripts
    persist.storage.directories = [".config/blender"];

    xdg.mimeApps.defaultApplications."application/x-blender" = ["blender.desktop"];
  };
}
