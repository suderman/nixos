# Users with services.wayvnc.enable in Home Manager; see that module.
{
  lib,
  config,
  flake,
  ...
}: let
  users = flake.lib.filterUsers config (user: user.services.wayvnc.enable);
  # vnc.HOST for a host's only user, or vnc-USER.HOST for each when several.
  route = user:
    if lib.length users == 1
    then "vnc"
    else "vnc-${user.home.username}";
in {
  # wayvnc checks passwords against its own PAM service.
  security.pam.services = lib.mkIf (users != []) {wayvnc = {};};

  # noVNC from LAN and tailnet only.
  services.traefik.proxy = lib.listToAttrs (map (user: {
      name = route user;
      value = "http://127.0.0.1:${toString user.services.wayvnc.webPort}";
    })
    users);

  # noVNC's server dates every file 1970, as the Nix store does, and sends no
  # cache policy, so browsers would keep an old client for years and a
  # revalidation always answers "not modified". The files are small: never
  # store them.
  services.traefik.dynamicConfigOptions.http.middlewares = lib.listToAttrs (map (user: {
      name = route user;
      value.headers.customResponseHeaders.Cache-Control = "no-store";
    })
    users);
}
