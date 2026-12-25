# services.traefik.enable = true;
{
  config,
  lib,
  pkgs,
  flake,
  ...
}: let
  cfg =
    config.services.traefik
    // {
      inherit (config.networking) hostName;
      inherit (flake.networking) ca domainName records;
      cert = "${cfg.dataDir}/cert";
      metricsPort = 81;
    };

  inherit (lib) genAttrs mapAttrs mkIf mkOption types unique;
  inherit (cfg.lib) mkHostNames mkMiddleware mkRouter mkService;
  hostList = description:
    mkOption {
      inherit description;
      type = with types; listOf str;
      default = [];
    };
in {
  imports = flake.lib.ls ./.;

  options.services.traefik = {
    proxy = mkOption {
      type = types.anything;
      default = {};
      description = "Reverse proxies keyed by service name.";
    };

    hostNames = hostList "All hostnames detected in Traefik rules.";
    internalHostNames = hostList "Hostnames covered by the local CA.";
    extraInternalHostNames = hostList "Additional names to include in local certificate generation.";
    externalHostNames = hostList "Hostnames that use an external certificate issuer.";
    privateHostNames = hostList "Private hostnames for Blocky.";
    publicHostNames = hostList "Public hostnames for external DNS.";

    records = mkOption {
      type = types.anything;
      default = {};
      description = "Private DNS records exported to Blocky.";
    };
  };

  config = mkIf cfg.enable {
    # Configure traefik service
    services.traefik = {
      hostNames = mkHostNames {};

      # Internal names use the local CA. External names use Let's Encrypt.
      internalHostNames = unique (mkHostNames {external = false;} ++ cfg.extraInternalHostNames);
      externalHostNames = mkHostNames {external = true;};

      # Visibility controls DNS independently of the certificate issuer.
      privateHostNames = mkHostNames {public = false;};
      publicHostNames = mkHostNames {public = true;};
      records = genAttrs cfg.privateHostNames (_: cfg.records.${cfg.hostName} or "127.0.0.1");

      package = pkgs.traefik;

      # Required so traefik is permitted to watch docker events
      group = "docker";

      # Static configuration
      staticConfigOptions = {
        api.insecure = false;
        api.dashboard = true;

        # Allow backend services to have self-signed certs
        serversTransport.insecureSkipVerify = true;

        # Watch docker events and discover services
        providers.docker = {
          endpoint = "unix:///var/run/docker.sock";
          exposedByDefault = false;
        };

        # Listen on port 80 and redirect to port 443
        entryPoints = {
          # Run everything on 443
          websecure = {
            address = ":443";
            transport.respondingTimeouts.readTimeout = "30m";
          };

          # Redirect http to https
          web.address = ":80";
          web.http.redirections.entrypoint = {
            to = "websecure";
            scheme = "https";
          };

          # Metrics for prometheus
          metrics.address = ":${toString cfg.metricsPort}";
        };

        metrics.addInternals = true;

        metrics.prometheus = {
          entryPoint = "metrics";
          buckets = ["0.100000" "0.300000" "1.200000" "5.000000"];
          addServicesLabels = true;
          addEntryPointsLabels = true;
        };

        # Let's Encrypt will check CloudFlare's DNS
        certificatesResolvers.resolver-dns.acme = {
          dnsChallenge.provider = "cloudflare";
          storage = "${cfg.dataDir}/cert.json";
          email = "dns@${cfg.domainName}";
        };

        global = {
          checkNewVersion = false;
          sendAnonymousUsage = false;
        };
      };

      # Dynamic configuration
      dynamicConfigOptions = {
        http = {
          # Generate traefik middlewares from configuration proxy
          middlewares =
            mapAttrs mkMiddleware cfg.proxy
            // {
              local.ipAllowList.sourceRange = [
                "127.0.0.1/32" # local host
                "192.168.0.0/16" # local network
                "10.0.0.0/8" # local network
                "172.16.0.0/12" # docker network
                "100.64.0.0/10" # vpn network
              ];
            };

          # Generate traefik services from configuration proxy
          # Traefik requires at least one service even when there are no proxies.
          services = mapAttrs mkService cfg.proxy // {noop = {};};

          # Generate traefik routers from configuration proxy
          routers =
            mapAttrs mkRouter cfg.proxy
            // {
              # Make available the traefik dashboard
              traefik = {
                entrypoints = "websecure";
                tls = {};
                rule = "Host(`${cfg.hostName}`) || Host(`traefik.${cfg.hostName}`)";
                middlewares = "local";
                service = "api@internal";
              };
            };
        };

        # Add every module certificate into the default store
        tls.certificates =
          map (name: {
            certFile = "${cfg.cert}/${name}.crt";
            keyFile = "${cfg.cert}/key";
          })
          cfg.internalHostNames;

        # Also change the default certificate
        tls.stores.default.defaultCertificate = {
          certFile = "${cfg.cert}/${cfg.hostName}.crt";
          keyFile = "${cfg.cert}/key";
        };
      };
    };

    # Persist data after reboots
    persist.storage.directories = [cfg.dataDir];

    # Give traefik user permission to read secrets
    users.users.traefik.extraGroups = ["secrets"];

    # CloudFlare DNS API Token
    # https://dash.cloudflare.com/profile/api-tokens
    # CF_DNS_API_TOKEN=xxxxxx
    age.secrets.cloudflare.rekeyFile = ./cloudflare.age;
    systemd.services.traefik = {
      # Certificates are loaded only at process start.
      requires = ["traefik-certs.service"];
      after = ["traefik-certs.service"];
      restartTriggers = [config.systemd.services.traefik-certs.script];
      serviceConfig.EnvironmentFile = [config.age.secrets.cloudflare.path];
    };

    # Certificates written before the persistent mount would be hidden by it.
    systemd.services.traefik-certs = {
      description = "Issue Traefik certificates from the local CA";
      unitConfig.RequiresMountsFor = [cfg.dataDir];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      path = [pkgs.openssl];
      script = let
        inherit (builtins) concatStringsSep toString;
        inherit (lib) concatMapStrings imap1;
        caKey = config.age.secrets.ca.path;

        # All IP addresses this host is reachable at
        addresses = concatStringsSep "\n" (
          imap1
          (i: x: "IP.${toString i} = ${x}")
          config.networking.addresses
        );

        # openssl config file for each hostName
        mkConfig = hostName:
          pkgs.writeTextFile {
            name = "openssl.cnf";
            text = ''
              [ req ]
              distinguished_name = req_distinguished_name
              req_extensions = v3_req

              [ req_distinguished_name ]
              commonName = ${hostName}

              [ v3_req ]
              basicConstraints = CA:FALSE
              keyUsage = nonRepudiation, digitalSignature, keyEncipherment
              subjectAltName = @alt_names

              [ alt_names ]
              DNS.1 = ${hostName}
              ${lib.optionalString (lib.hasInfix "." hostName) "DNS.2 = *.${hostName}"}
              ${addresses}
            '';
          };

        # openssl commands for each hostName
        perHostName = hostName: let
          opensslConfig = mkConfig hostName;
        in
          # bash
          ''
            openssl req -new \
              -key ${cfg.cert}/key \
              -config ${opensslConfig} \
              -extensions v3_req \
              -subj "/CN=${hostName}" \
              -out ${cfg.cert}/csr

            openssl x509 -req \
              -days 365 \
              -in ${cfg.cert}/csr \
              -extfile ${opensslConfig} \
              -extensions v3_req \
              -CA ${cfg.ca} \
              -CAkey ${caKey} \
              -CAserial ${cfg.cert}/serial \
              -out ${cfg.cert}/${hostName}.crt

            rm -f ${cfg.cert}/csr
          '';
      in
        # bash
        ''
          mkdir -p ${cfg.cert}
          chmod 775 ${cfg.cert}
          [[ -e ${cfg.cert}/key ]] || openssl genrsa -out ${cfg.cert}/key 4096
          [[ -e ${cfg.cert}/serial ]] || echo 01 > ${cfg.cert}/serial
          if [[ -f ${caKey} ]]; then
            ${concatMapStrings perHostName cfg.internalHostNames}
          fi
          chown -R traefik:traefik ${cfg.cert}
        '';
    };

    # Configure prometheus to check traefik's metrics
    services.prometheus = {
      scrapeConfigs = [
        {
          job_name = "traefik";
          static_configs = [
            {targets = ["127.0.0.1:${toString cfg.metricsPort}"];}
          ];
        }
      ];
    };

    # Open up the firewall for http and https
    networking.firewall.allowedTCPPorts = [80 443];
  };
}
