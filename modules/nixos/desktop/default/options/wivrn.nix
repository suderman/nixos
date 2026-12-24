{
  config,
  flake,
  lib,
  pkgs,
  ...
}: {
  config = lib.mkIf (flake.lib.anyUser config (user: user.services.wivrn.enable)) {
    # Not started at login. Open WiVRn from the launcher to play.
    services.wivrn = {
      enable = true;
      openFirewall = true;
      # Encode on the graphics card. The stock build leaves NVIDIA's encoder out.
      package = pkgs.wivrn.override {
        cudaSupport = lib.elem "nvidia" config.services.xserver.videoDrivers;
      };
    };
  };
}
