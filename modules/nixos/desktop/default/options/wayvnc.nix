# Users with services.wayvnc.enable in Home Manager; see that module.
{
  lib,
  config,
  flake,
  ...
}: let
  users = flake.lib.filterUsers config (user: user.services.wayvnc.enable);
in {
  # wayvnc checks passwords against its own PAM service.
  security.pam.services = lib.mkIf (users != []) {wayvnc = {};};

  # noVNC from LAN and tailnet only: vnc.HOST for a host's only user, or
  # vnc-USER.HOST for each when several have it.
  services.traefik.proxy = lib.listToAttrs (map (user: {
      name =
        if lib.length users == 1
        then "vnc"
        else "vnc-${user.home.username}";
      value = "http://127.0.0.1:${toString user.services.wayvnc.webPort}";
    })
    users);
}
