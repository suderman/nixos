# services.mirli.enable = true;
{
  config,
  flake,
  lib,
  ...
}: let
  cfg = config.services.mirli;
in {
  options.services.mirli = {
    enable = lib.mkEnableOption "Mirli sound effect, speech and music generation in a CUDA container";

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/data/mirli";
      description = "Persistent directory for voices, projects and generated audio.";
    };

    modelsDir = lib.mkOption {
      type = lib.types.str;
      default = "${cfg.dataDir}/models";
      defaultText = lib.literalExpression ''"''${config.services.mirli.dataDir}/models"'';
      description = "Directory for downloaded models, which can live outside snapshots and backups.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "jon";
      description = "Existing host user that owns Mirli's data and runs the container process.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Existing host group that owns Mirli's data.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 17494;
      description = "Loopback port for Mirli's web UI, HTTP API and MCP server.";
    };

    name = lib.mkOption {
      type = lib.types.str;
      default = "mirli";
      description = "Private Traefik proxy name.";
    };
  };

  config = lib.mkIf cfg.enable {
    tmpfiles.directories =
      map (target: {
        inherit target;
        inherit (cfg) user group;
        mode = "2775";
      })
      [cfg.dataDir cfg.modelsDir];

    virtualisation.oci-containers.containers.mirli = {
      inherit (flake.inputs.pins.default.containers.mirli) image;
      user = "${toString config.users.users.${cfg.user}.uid}:${toString config.users.groups.${cfg.group}.gid}";
      volumes = ["${cfg.dataDir}:/data" "${cfg.modelsDir}:/data/models"];
      ports = ["127.0.0.1:${toString cfg.port}:17494"];
      environment = {
        HOME = "/data";
        # Versions come from the pins flake.
        MIRLI_UPDATE_CHECK = "0";
        # Without this, /mcp refuses any name but loopback.
        MIRLI_ALLOWED_HOSTS = config.services.traefik.lib.mkHostName cfg.name;
      };
      extraOptions = [
        "--device=nvidia.com/gpu=all"
        "--cap-drop=ALL"
        "--security-opt=no-new-privileges"
        "--read-only"
        "--tmpfs=/tmp:rw,nosuid,nodev,mode=1777"
      ];
    };

    systemd.services.docker-mirli = {
      after = ["systemd-tmpfiles-setup.service" "nvidia-container-toolkit-cdi-generator.service"];
      requires = ["nvidia-container-toolkit-cdi-generator.service"];
      unitConfig.RequiresMountsFor = [cfg.dataDir];
      # The container keeps its own mount, so an idle unmount on the host must not stop it.
      unitConfig.WantsMountsFor = [cfg.modelsDir];
    };

    services.traefik = {
      enable = true;
      proxy.${cfg.name} = "http://127.0.0.1:${toString cfg.port}";
      # Keep the browser Host/Origin match instead of rewriting Host to loopback.
      dynamicConfigOptions.http.middlewares.${cfg.name}.headers.customRequestHeaders.Host =
        lib.mkForce (config.services.traefik.lib.mkHostName cfg.name);
    };
  };
}
