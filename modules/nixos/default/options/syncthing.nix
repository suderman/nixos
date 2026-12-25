{
  config,
  lib,
  hostName,
  flake,
  ...
}: let
  inherit (lib) listToAttrs map;
  syncPort = 22000; # tcp/udp
  webguiPort = 8384; # tcp
  discoveryPort = 21027; # udp

  users = flake.lib.filterUsers config (user: user.services.syncthing.enable);
  ports = base: map (user: base + user.home.portOffset) users;
in {
  networking.firewall = lib.mkIf (users != []) {
    allowedTCPPorts = ports syncPort ++ ports webguiPort;
    allowedUDPPorts = ports syncPort ++ [discoveryPort];
  };

  # Enable reverse proxy { "syncthing-jon" = "http://cog:8384"; }
  services.traefik.proxy = listToAttrs (map (user:
    with user.home; {
      name = "syncthing-${username}";
      value = "http://${hostName}:${toString (webguiPort + portOffset)}";
    })
  users);
}
