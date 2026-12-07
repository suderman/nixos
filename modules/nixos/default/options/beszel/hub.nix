# services.beszel.enable = true;
{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}: let
  cfg = config.services.beszel;
  inherit (builtins) toString;
  inherit (lib) mkIf mkEnableOption mkOption types mkAfter;
  port = 8090;
  identities = flake.lib.identities.at flake;

  # Beszel's fixed key path; it holds the active generation's legacy
  # (Ed25519) key, since Beszel accepts no other type.
  sshKey = "${cfg.dataDir}/beszel_data/id_ed25519";
  sshPubKey = identities.active.userLegacyPublic "beszel";
in {
  options.services.beszel.enable = mkEnableOption "Beszel hub";

  config = mkIf cfg.enable {
    # tmpfiles.directories = [{
    #   target = "${cfg.dataDir}/hub";
    #   user = "beszel";
    # }];

    systemd.services.beszel-hub = {
      wantedBy = ["multi-user.target"];
      serviceConfig = {
        User = "beszel";
        Group = "beszel";
        Restart = "always";
        # WorkingDirectory = "${cfg.dataDir}/hub";
        WorkingDirectory = cfg.dataDir;
        ExecStart = "${cfg.package}/bin/beszel-hub serve --http '0.0.0.0:${toString port}'";
        RestartSec = "5";
      };
      startLimitIntervalSec = 180;
      startLimitBurst = 30;
    };

    services.traefik.proxy."beszel" = port;

    # Write beszel ssh keys
    system.activationScripts.users.text = let
      inherit (perSystem.self) mkScript;
      inherit (config.identityRotation) hexPath;

      # Derive the active generation's key for the beszel user
      text =
        # bash
        ''
          mkdir -p $(dirname ${sshKey})
          cat ${sshPubKey} >${sshKey}.pub
          if [[ -f ${hexPath} ]]; then
            ${identities.writePrivate pkgs {
              gen = identities.active;
              root = hexPath;
              kind = "user";
              subject = "beszel";
              slot = "ssh-legacy";
              path = sshKey;
              public = "${sshKey}.pub";
            }}
          fi
          rm -f ${sshKey}.current ${sshKey}.next ${sshKey}.next.pub
          [[ -f ${sshKey} ]] && chmod 600 ${sshKey}
          chmod 644 ${sshKey}.pub
          chown beszel:beszel ${sshKey}*
        '';

      path = [perSystem.self.derive perSystem.self.sshed];
    in
      mkAfter "${mkScript {inherit text path;}}";
  };
}
