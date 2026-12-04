{
  config,
  lib,
  pkgs,
  ...
}: {
  options.programs.moonlight.enable = lib.mkEnableOption "the Moonlight streaming client";

  config = lib.mkIf config.programs.moonlight.enable {
    home.packages = [
      pkgs.moonlight-qt
      # QSettings reads this as a default. Each user's pairing file stays writable.
      (pkgs.writeTextDir "etc/xdg/Moonlight Game Streaming Project/Moonlight.conf" ''
        [General]
        capturesyskeys=2
      '')
    ];

    persist.storage.directories = [
      {
        directory = ".config/Moonlight Game Streaming Project";
        mode = "0700";
      }
    ];

    # Toggle mouse and keyboard capture with keypad Enter in Moonlight.
    services.keyd.windows."com.moonlight_stream.Moonlight".kpenter = "C-A-S-z";
  };
}
