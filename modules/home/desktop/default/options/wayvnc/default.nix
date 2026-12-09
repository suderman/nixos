# services.wayvnc.enable = true;
# This desktop in a browser: wayvnc on localhost, noVNC beside it, and Traefik in
# front as vnc.HOST, or vnc-USER.HOST when several users on the host have it (the
# NixOS module of the same name). Logins are the
# user's own password through PAM. noVNC speaks none of wayvnc's RSA-AES types
# (5 and 129), so relaxed encryption adds Apple's ARD login (30) for it; the
# browser leg is TLS through Traefik and wayvnc listens only on loopback.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.wayvnc;
  stateDir = ".local/state/wayvnc";
  rsaKey = "${config.home.homeDirectory}/${stateDir}/rsa_key.pem";

  # noVNC's files with an index, so the bare URL opens the client, and a
  # vnc.html that adds the extra-keys strip and keeps it above a phone's
  # keyboard. The build fails if either marker leaves upstream's vnc.html.
  webDir = pkgs.runCommand "novnc-web" {} ''
    mkdir $out
    ln -s ${pkgs.novnc}/share/webapps/novnc/* $out/
    rm $out/vnc.html
    substitute ${pkgs.novnc}/share/webapps/novnc/vnc.html $out/vnc.html \
      --replace-fail 'user-scalable=no">' 'user-scalable=no, interactive-widget=resizes-content">' \
      --replace-fail '</head>' '<link rel="stylesheet" href="extra-keys.css"><script type="module" src="extra-keys.js"></script></head>'
    cp ${./extra-keys.js} $out/extra-keys.js
    cp ${./extra-keys.css} $out/extra-keys.css
    ln -s vnc.html $out/index.html
  '';
in {
  options.services.wayvnc = {
    webPort = lib.mkOption {
      type = lib.types.port;
      default = 6080 + config.home.portOffset;
      description = "Local port where noVNC serves its browser client for Traefik.";
    };
    output = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Wayland output to capture, or null to use wayvnc's default.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.wayvnc = {
      autoStart = true;
      settings = {
        address = "127.0.0.1";
        port = 5900 + config.home.portOffset;
        enable_auth = true;
        enable_pam = true;
        relax_encryption = true;
        rsa_private_key_file = rsaKey;
      };
    };

    # Draw the pointer into the frames: Hyprland's separate cursor capture
    # sends noVNC no visible cursor. Restart when the config file changes.
    systemd.user.services.wayvnc = {
      Unit.X-Restart-Triggers = [config.xdg.configFile."wayvnc/config".source];
      Service.ExecStart = lib.mkForce [
        (lib.escapeShellArgs ([(lib.getExe cfg.package) "--render-cursor"]
            ++ lib.optional (cfg.output != null) "--output=${cfg.output}"))
      ];
    };

    # wayvnc needs the RSA key before it starts; make one the first time.
    systemd.user.services.wayvnc.Service.ExecStartPre = lib.getExe (pkgs.self.mkScript {
      name = "wayvnc-rsa-key";
      path = [pkgs.openssh];
      text =
        # bash
        ''
          [[ -s ${rsaKey} ]] && exit 0
          install -d -m 700 "$(dirname ${rsaKey})"
          ssh-keygen -q -m pem -t rsa -b 4096 -N "" -f ${rsaKey}
        '';
    });

    systemd.user.services.novnc = {
      Unit = {
        Description = "noVNC browser client for wayvnc";
        # Explicit ordering after the target keeps it from adding the reverse
        After = [cfg.systemdTarget "wayvnc.service"];
        PartOf = [cfg.systemdTarget];
      };
      Service = {
        ExecStart = "${lib.getExe' pkgs.novnc "novnc"} --listen 127.0.0.1:${toString cfg.webPort} --vnc 127.0.0.1:${toString cfg.settings.port} --web ${webDir} --file-only";
        Restart = "on-failure";
      };
      Install.WantedBy = [cfg.systemdTarget];
    };

    persist.scratch.directories = [
      {
        directory = stateDir;
        mode = "0700";
      }
    ];
  };
}
