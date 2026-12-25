{
  config,
  lib,
  perSystem,
  flake,
  ...
}: let
  inherit (config.networking) hostName;
  users = flake.lib.filterUsers config (user: user.services.camofox-browser.enable);
  runFileFor = runDir: profile: kind: "${runDir}/camofox-${profile}-${kind}";

  vncProfiles = lib.concatMap (user: let
    cfg = user.services.camofox-browser;
  in
    map (profile: {
      name = "${profile}-${cfg.name}";
      host = "${profile}.${cfg.name}.${hostName}";
      helperPort = user.lib.camofox.helperPortFor profile;
      vncPort = user.lib.camofox.vncPortFor profile;
    }) (lib.optionals cfg.enableVnc (lib.unique cfg.profiles)))
  users;
in {
  system.activationScripts.camofox-browser-keys = let
    inherit (perSystem.self) mkScript derive;
    hex = config.identityRotation.hexPath;

    perUser = user: let
      inherit (user.home) username;
      profiles = lib.unique user.services.camofox-browser.profiles;
      runDir = user.services.camofox-browser.runDir;
      seed = "camofox:${user.home.username}:${config.networking.hostName}";
    in
      lib.concatMapStrings (profile:
        # bash
        ''
          key="$(mktemp)"
          install -dm700 -o ${username} -g users ${runDir}

          ${(flake.lib.identities.at flake).active.derive "secret" "${seed}:${profile}:api-key" "value"} <${hex} >$key
          install -m600 -o ${username} -g users $key ${runFileFor runDir profile "api-key"}

          ${(flake.lib.identities.at flake).active.derive "secret" "${seed}:${profile}:access-key" "value"} <${hex} >$key
          install -m600 -o ${username} -g users $key ${runFileFor runDir profile "access-key"}

          ${(flake.lib.identities.at flake).active.derive "secret" "${seed}:${profile}:admin-key" "value"} <${hex} >$key
          install -m600 -o ${username} -g users $key ${runFileFor runDir profile "admin-key"}
          rm -f $key
        '')
      profiles;

    text = lib.concatMapStrings (user:
      # bash
      ''
        if [[ -f ${hex} ]]; then
          ${
          if perUser user == ""
          then ":"
          else perUser user
        }
        fi
      '')
    users;
    path = [derive];
  in
    lib.mkAfter ''
      # Derive Camofox secrets into each user's run directory
      ${mkScript {inherit text path;}}
    '';

  services.traefik.proxy = lib.listToAttrs (
    lib.concatMap (user: let
      cfg = user.services.camofox-browser;
    in
      lib.mapAttrsToList (profile: url: {
        name = "api-${profile}-${cfg.name}";
        value = {
          hostName = "api.${profile}.${cfg.name}.${hostName}";
          inherit url;
        };
      })
      cfg.apiUrls)
    users
  );

  services.traefik.dynamicConfigOptions.http = {
    services = lib.listToAttrs (lib.concatMap (profile: [
        {
          name = "${profile.name}-vnc-helper";
          value.loadBalancer.servers = [{url = "http://127.0.0.1:${toString profile.helperPort}";}];
        }
        {
          name = "${profile.name}-vnc";
          value.loadBalancer.servers = [{url = "http://127.0.0.1:${toString profile.vncPort}";}];
        }
      ])
      vncProfiles);

    routers = lib.listToAttrs (lib.concatMap (profile: let
        common = {
          entrypoints = "websecure";
          tls = true;
          middlewares = ["local"];
        };
      in [
        {
          name = "${profile.name}-root";
          value =
            common
            // {
              rule = ''Host(`${profile.host}`) && (Path("/") || Path("/wake"))'';
              priority = 100;
              service = "${profile.name}-vnc-helper";
            };
        }
        {
          name = "${profile.name}-vnc";
          value =
            common
            // {
              rule = ''Host(`${profile.host}`) && PathPrefix("/")'';
              priority = 10;
              service = "${profile.name}-vnc";
            };
        }
      ])
      vncProfiles);
  };
}
