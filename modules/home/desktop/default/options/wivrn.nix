# services.wivrn.enable = true;
{
  config,
  lib,
  ...
}: {
  options.services.wivrn.enable = lib.options.mkEnableOption "WiVRn, which streams PC VR to a headset";

  config = lib.mkIf config.services.wivrn.enable {
    # Settings, and the headsets paired with this host
    persist.storage.directories = [
      {
        directory = ".config/wivrn";
        mode = "0700";
      }
    ];
  };
}
