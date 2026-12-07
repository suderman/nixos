# services.ntfy-sh.enable = true;
{
  config,
  flake,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.ntfy-sh;
  inherit (lib) mkIf mkOption types;
  port = 2586;
in {
  options.services.ntfy-sh = {
    name = mkOption {
      type = types.str;
      default = "ntfy";
    };
  };

  config = mkIf cfg.enable {
    # The 26.05 binary cannot read the migrated ntfy database.
    services.ntfy-sh.package = lib.mkDefault flake.inputs.nixpkgs-ntfy.legacyPackages.${pkgs.stdenv.hostPlatform.system}.ntfy-sh;

    # Open firewall
    networking.firewall.allowedTCPPorts = [port];

    # Use reverse proxy
    services.ntfy-sh.settings = {
      base-url = "https://${cfg.name}.${config.networking.hostName}";
      behind-proxy = true;
      listen-http = "0.0.0.0:${toString port}";
    };

    # Create reverse proxy
    services.traefik.proxy.${cfg.name} = "http://127.0.0.1:2586";
  };
}
