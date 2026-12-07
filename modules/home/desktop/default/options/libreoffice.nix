{
  config,
  lib,
  ...
}: {
  config = lib.mkIf config.programs.libreoffice.enable {
    # Persist wizard flag and UI settings across reboots (impermanence).
    # ~/.config/libreoffice/4/user/registrymodifications.xcu holds first-run
    # state; without persistence the wizard reappears after root is wiped.
    persist.scratch.directories = [".config/libreoffice"];
  };
}
