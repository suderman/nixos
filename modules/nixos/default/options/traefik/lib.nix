{
  config,
  lib,
  flake,
  ...
}: let
  cfg =
    config.services.traefik
    // {
      inherit (config.networking) hostName;
      inherit (flake.networking) domainName;
    };
  inherit (lib) mkOption types;

  mkHostName = arg: let
    url = builtins.match "https?://([^/:?#]+).*" arg;
  in
    if url != null
    then builtins.head url
    else if lib.hasInfix "." arg
    then arg
    else "${arg}.${cfg.hostName}";

  # Keep certificate generation and router TLS defaults in agreement.
  isExternal = hostName:
    hostName
    != cfg.hostName
    && ! lib.hasSuffix ".${cfg.hostName}" hostName
    && ! builtins.elem hostName cfg.extraInternalHostNames;

  # Names under the fleet domain use Let's Encrypt but stay private unless marked public.
  publicByDefault = hostName: isExternal hostName && ! lib.hasSuffix ".${cfg.domainName}" hostName;

  mkHostNames = {
    public ? null,
    external ? null,
  }: let
    inherit (builtins) attrValues concatMap filter;
    routerRules = map (router: router.rule) (attrValues cfg.dynamicConfigOptions.http.routers);
    labelRules = filter (lib.hasPrefix "--label=traefik.http.routers.") (
      concatMap (container: container.extraOptions) (attrValues config.virtualisation.oci-containers.containers)
    );

    # A rule may contain several Host matchers and unrelated path matchers.
    namesForRule = rule: let
      matches = builtins.split "Host[(]`([^`]+)`[)]" rule;
      names = map builtins.head (filter builtins.isList matches);
    in
      if public != null && public != builtins.elem "PUBLIC" names
      then []
      else filter (name: name != "PUBLIC" && (external == null || external == isExternal name)) names;
  in
    lib.unique (
      lib.optional (public != true && external != true) "local"
      ++ concatMap namesForRule (routerRules ++ labelRules)
    );

  # Proxy entries accept a port, a URL, or an attribute set with overrides.
  proxyAttrs = value:
    if builtins.isInt value
    then {url = "http://127.0.0.1:${toString value}";}
    else if builtins.isString value
    then {url = value;}
    else value;

  mkService = _: value: {
    loadBalancer.servers = [{inherit (proxyAttrs value) url;}];
  };

  mkMiddleware = _: value: {
    headers.customRequestHeaders.Host = mkHostName (proxyAttrs value).url;
  };

  # mkHostNames reads the PUBLIC marker from both file and container rules.
  hostRule = hostName: public:
    "Host(`${hostName}`)" + lib.optionalString public " || Host(`PUBLIC`)";

  mkRouter = name: value: let
    proxy = proxyAttrs value;
    hostName = proxy.hostName or (mkHostName name);
    external = isExternal hostName;
    public = lib.defaultTo (publicByDefault hostName) (proxy.public or null);
    tls =
      if (proxy.tls or null) != null
      then proxy.tls
      else if external
      then {
        certresolver = "resolver-dns";
        domains = [
          {
            main = hostName;
            sans = "*.${hostName}";
          }
        ];
      }
      else true;
  in {
    inherit tls;
    entrypoints =
      if tls == false
      then "web"
      else "websecure";
    rule = hostRule hostName public;
    middlewares = (proxy.middlewares or []) ++ [name] ++ lib.optional (!public) "local";
    service = name;
  };

  # OCI labels accept a name, [name port scheme], or explicit overrides.
  mkLabels = args: let
    fromAttrs = {
      name,
      hostName ? mkHostName name,
      tls ? null,
      public ? null,
      middlewares ? [],
      port ? null,
      scheme ? null,
      ...
    }: let
      id = lib.replaceStrings ["."] ["_"] name;
      router = "--label=traefik.http.routers.${id}";
      server = "--label=traefik.http.services.${id}.loadbalancer.server";
      external = isExternal hostName;
      isPublic = lib.defaultTo (publicByDefault hostName) public;
      tlsLabels =
        if builtins.isList tls
        then tls
        else if tls == false
        then []
        else if external && tls == null
        then [
          "${router}.tls.certresolver=resolver-dns"
          "${router}.tls.domains[0].main=${hostName}"
          "${router}.tls.domains[0].sans=*.${hostName}"
        ]
        else ["${router}.tls=true"];
    in
      [
        "--label=traefik.enable=true"
        "${router}.entrypoints=${
          if tls == false
          then "web"
          else "websecure"
        }"
        "${router}.rule=${hostRule hostName isPublic}"
        "${router}.service=${id}"
      ]
      ++ tlsLabels
      ++ lib.optional (!isPublic) "${router}.middlewares=local@file"
      ++ middlewares
      ++ lib.optional (port != null) "${server}.port=${toString port}"
      ++ lib.optional (scheme != null) "${server}.scheme=${toString scheme}";
  in
    if builtins.isString args
    then fromAttrs {name = args;}
    else if builtins.isList args
    then
      fromAttrs {
        name = builtins.head args;
        port =
          if builtins.length args > 1
          then builtins.elemAt args 1
          else null;
        scheme =
          if builtins.length args > 2
          then builtins.elemAt args 2
          else null;
      }
    else if builtins.isAttrs args
    then fromAttrs args
    else [];

  # Aliases accept a hostname, [hostName public], or named arguments.
  mkAlias = name: args: let
    alias = {
      hostName,
      public ? publicByDefault hostName,
      ...
    }: {
      "${hostName}" = {
        url = "https://${mkHostName name}";
        inherit public;
      };
    };
  in
    if builtins.isString args
    then alias {hostName = args;}
    else if builtins.isList args
    then
      alias {
        hostName = builtins.head args;
        public = builtins.elemAt args 1;
      }
    else if builtins.isAttrs args
    then alias args
    else {};

  helpers = {inherit mkHostName mkHostNames mkService mkMiddleware mkRouter mkLabels mkAlias;};
in {
  options.services.traefik.lib = mkOption {
    type = types.anything;
    readOnly = true;
    default = helpers;
  };
  config.lib.traefik = helpers;
}
