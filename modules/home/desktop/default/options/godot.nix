# programs.godot.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.godot;
  # Godot looks for templates in a directory named for its exact version
  templates = lib.replaceStrings ["-"] ["."] cfg.package.version;
in {
  options.programs.godot = {
    enable = lib.options.mkEnableOption "Godot";
    package = lib.mkPackageOption pkgs "godot_4" {
      example = "pkgs.godot_4-mono";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [cfg.package];

    # Export templates matching the editor, so exports survive Godot upgrades
    # and the editor never downloads 2 GB into persisted storage
    xdg.dataFile."godot/export_templates/${templates}".source = "${cfg.package.export-templates-bin}/share/godot/export_templates/${templates}";

    persist.storage.directories = [
      ".config/godot" # editor settings, project list, feature profiles, script templates
      ".local/share/godot/app_userdata" # user:// data of projects run from the editor
    ];
  };
}
