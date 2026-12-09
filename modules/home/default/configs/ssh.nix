{
  config,
  osConfig,
  lib,
  flake,
  pkgs,
  ...
}: let
  cfg = config.programs.ssh;
  gcr = osConfig.services.gnome.gcr-ssh-agent.enable or false;

  inherit (builtins) filter listToAttrs;
  inherit (lib) head nameValuePair;
  inherit (config.home) username;

  # Raw per-zone address maps from `zones/*/default.nix`, e.g.
  # {
  #   home = { hub = "10.1.0.4"; ...; };
  #   tail = { hub = "100.x.x.x"; ...; };
  # }
  inherit (flake.networking) zones;
  inherit (flake.lib) identityRotation;
  identities = flake.lib.identities.at flake;
  zoneNames = builtins.attrNames zones;

  # NixOS hosts declared in `hosts/<name>/configuration.nix` that also have a
  # primary record in `flake.networking.records`. Exclude `iso` because it is an
  # installer image, not an SSH target.
  flakeHosts =
    filter
    (host: host != "iso" && builtins.hasAttr host flake.networking.records)
    (flake.lib.ls {
      path = flake + /hosts;
      dirsWith = ["configuration.nix"];
      dirsExcept = [];
      asPath = false;
    });

  # Flatten all zone records into a list of `{ name, zone }` pairs so we can
  # generate both fully qualified aliases (`hub.home`) and short aliases
  # (`logos`) from one source of truth.
  zoneRecords = builtins.concatLists (
    map
    (zone:
      map (name: {inherit name zone;}) (builtins.attrNames zones.${zone}))
    zoneNames
  );

  # All zones where a given record name exists. Used to decide whether a short
  # alias is unambiguous.
  zoneNamesFor = name: filter (zone: builtins.hasAttr name zones.${zone}) zoneNames;

  # For real flake hosts, resolve the host's primary zone by comparing the
  # host's primary address (`flake.networking.records.<host>`) against the raw
  # zone maps. This mirrors the repo rule that `networking.domain` selects the
  # primary SSH/DNS identity for each host.
  primaryZoneFor = host: let
    primaryIp = flake.networking.records.${host} or null;
    matches = filter (zone: primaryIp != null && (zones.${zone}.${host} or null) == primaryIp) zoneNames;
  in
    if matches == []
    then null
    else head matches;

  # Fleet hosts are trusted only through the system known hosts, which the
  # identity rotation keeps current, never ~/.ssh/known_hosts, whose saved
  # keys go stale when host keys rotate. They pin the hybrid host key once
  # only hybrid keys are trusted.
  mkBlock = {
    hostName,
    user ? username,
    port ? null,
    fleet ? false,
  }:
    {
      HostName = hostName;
      User = user;
    }
    // lib.optionalAttrs (port != null) {Port = port;}
    // lib.optionalAttrs fleet {UserKnownHostsFile = "none";}
    // lib.optionalAttrs (fleet && identities.pinHostKeyAlgorithm) {HostKeyAlgorithms = "ssh-mldsa44-ed25519";};

  # Every zone record gets a fully qualified alias like `logos.home`. These are
  # always safe because they preserve the zone context explicitly.
  longBlocks = listToAttrs (
    map (record:
      nameValuePair "${record.name}.${record.zone}" (mkBlock {
        hostName = "${record.name}.${record.zone}";
        fleet = builtins.elem record.name flakeHosts;
      }))
    zoneRecords
  );

  # Real flake hosts also get a short alias using their primary zone, e.g.
  # `cog -> cog.tail` and `eve -> eve.work`. Even if a host exists in multiple
  # zones, the short alias should track the host's primary flake identity.
  shortHostBlocks = listToAttrs (
    map (host:
      nameValuePair host (mkBlock {
        hostName = "${host}.${primaryZoneFor host}";
        fleet = true;
      }))
    (filter (host: primaryZoneFor host != null) flakeHosts)
  );

  # Non-host zone records get short aliases only when the name is unique across
  # all zones. Example: `logos -> logos.home` is safe, but `cog` is not.
  shortZoneBlocks = let
    names = lib.unique (map (record: record.name) zoneRecords);
  in
    listToAttrs (
      map (name: let
        hostZones = zoneNamesFor name;
      in
        nameValuePair name (mkBlock {
          hostName = "${name}.${head hostZones}";
        }))
      (filter (name: !builtins.elem name flakeHosts && builtins.length (zoneNamesFor name) == 1) names)
    );

  # Repo-wide exceptions that cannot be inferred from zones alone.
  # Example: `sim` is reachable over an SSH port forward on localhost, not by
  # its tailnet address.
  sharedOverrides = {
    sim = mkBlock {
      hostName = "localhost";
      port = 2222;
    };
  };

  # Primary keys first: fleet hosts accept only those, and the server decides,
  # so offering the legacy Ed25519 and ECDSA P-384 keys costs nothing and keeps
  # external hosts without hybrid support, or that accept only NIST curves or
  # RSA, working. id_rsa stays until it is retired.
  sshIdentityFiles = let
    keysOf = gen: map (k: "~/${k.path}") gen.userSshPrivate;
  in
    (
      if !identityRotation.active
      then keysOf identities.current
      else if identityRotation.useNext
      then keysOf identities.next ++ keysOf identities.current
      else keysOf identities.current ++ keysOf identities.next
    )
    ++ ["~/.ssh/id_rsa"];

  # The Host blocks alone, for machines outside Home Manager such as Termux,
  # which keep their own keys, agent, and `Host *` defaults.
  sshValue = value:
    if builtins.isBool value
    then
      (
        if value
        then "yes"
        else "no"
      )
    else toString value;
  sshBlock = entry: let
    inherit (entry) data;
  in
    lib.concatStringsSep "\n" (
      [data.header]
      ++ lib.concatLists (lib.mapAttrsToList
        (key: value: map (item: "  ${key} ${sshValue item}") (lib.toList value))
        (removeAttrs data ["header"]))
    );
  sshHosts = pkgs.writeText "ssh-hosts.conf" (
    "# Generated by Home Manager from the NixOS flake's zones. Do not edit.\n\n"
    + lib.concatMapStringsSep "\n\n" sshBlock (lib.attrValues (removeAttrs cfg.settings ["*"]))
    + "\n"
  );

  # Syncthing needs portable contents, not a /nix/store symlink. Each file is
  # renamed into place atomically, and only when it changed.
  exportHosts = pkgs.writeShellApplication {
    name = "export-ssh-hosts";
    runtimeInputs = [pkgs.coreutils pkgs.diffutils];
    text = ''
      dir="$HOME/profile/apps/ssh"
      mkdir -p "$dir"
      put() {
        dest="$dir/$2"
        if [ ! -L "$dest" ] && cmp -s "$1" "$dest"; then
          return
        fi
        tmp=$(mktemp "$dest.XXXXXX")
        cp "$1" "$tmp"
        chmod 600 "$tmp"
        mv -fT "$tmp" "$dest"
      }
      put ${sshHosts} hosts.conf
      # Fleet host blocks set UserKnownHostsFile none, so Termux trusts fleet
      # host keys only through this copy of the system known hosts.
      if [ -f /etc/ssh/ssh_known_hosts ]; then
        put /etc/ssh/ssh_known_hosts ssh_known_hosts
      fi
      if [ -f "$HOME/.ssh/config.local" ]; then
        put "$HOME/.ssh/config.local" config.local
      fi
    '';
  };
in {
  options.programs.ssh.exportHosts = lib.mkEnableOption "exporting the generated SSH host blocks, the system known hosts and ~/.ssh/config.local to the synced profile for Termux (enable on one host only)";

  config.programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    # Optional local overlay outside the public flake for work/client/public
    # hosts you do not want to publish. OpenSSH tolerates missing include
    # targets here, so a machine without `~/.ssh/config.local` still works.
    includes = ["~/.ssh/config.local"];

    # Home Manager renders `Host *` at the bottom when it is expressed as the
    # default match block, which is where SSH expects broad fallback settings.
    # Put shared defaults here instead of `extraConfig` so ordering stays
    # stable and explicit.
    settings =
      longBlocks
      // shortHostBlocks
      // shortZoneBlocks
      // sharedOverrides
      // {
        "*" = {
          IdentityFile = sshIdentityFiles;
          IdentitiesOnly = true;
          AddKeysToAgent = "8h";
          ForwardAgent = false;
          ControlMaster = "auto";
          ControlPath = "~/.ssh/control-%C";
          ControlPersist = "10m";
          StrictHostKeyChecking = "accept-new";
          LogLevel = "ERROR";
        };
      };
  };

  # Hosts with GNOME Keyring (Hyprland and GNOME desktops) use its gcr-ssh-agent,
  # which unlocks the key with the passphrase saved in the login keyring, so
  # logging in is enough. Everywhere else, start a plain ssh-agent. Keep its
  # default identity lifetime aligned with the `Host *` AddKeysToAgent value.
  options.programs.ssh.agentSocket = lib.mkOption {
    type = lib.types.str;
    readOnly = true;
    default =
      if gcr
      then "gcr/ssh"
      else config.services.ssh-agent.socket;
    description = "The SSH agent's socket relative to $XDG_RUNTIME_DIR, for user services that need SSH_AUTH_SOCK.";
  };

  config.services.ssh-agent = {
    enable = !gcr;
    defaultMaximumIdentityLifetime = 28800; # 8h
  };

  # Home Manager's agent modules enable this for their own agents; gcr-ssh-agent
  # comes from NixOS, so enable it here or shells never export the socket.
  config.sshAuthSock = lib.mkIf gcr {
    enable = true;
    systemd.socketProviderUnit = "gcr-ssh-agent.socket";
    initialization = {
      bash = ''export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/gcr/ssh"'';
      fish = ''set -x SSH_AUTH_SOCK "$XDG_RUNTIME_DIR/gcr/ssh"'';
      nushell = ''$env.SSH_AUTH_SOCK = $"($env.XDG_RUNTIME_DIR)/gcr/ssh"'';
    };
  };

  # Termux reads these through ~/profile, which Syncthing carries to the phone.
  config.home.activation.exportSshHosts = lib.mkIf cfg.exportHosts (
    lib.hm.dag.entryAfter ["writeBoundary"] ''
      $DRY_RUN_CMD ${lib.getExe exportHosts}
    ''
  );
}
