# Configure agenix to work with derived identity and ssh keys
#
# A host needs one private item before agenix can run: its age identity
# (scheme 1: the SSH host key; scheme 2: a post-quantum age identity), received
# with `sshed` at bootstrap or pushed by `nixos rotation push`. Everything else
# is derived from the decrypted root in activation. lib/identities.nix names
# the files of each derivation scheme.
{
  config,
  lib,
  hostName,
  pkgs,
  perSystem,
  flake,
  ...
}: let
  identities = flake.lib.identities.at flake;
  rotation = flake.lib.identityRotation // {inherit (config.identityRotation) active;};
  storage = config.persist.storage.path;

  # Private and public files of one generation's host identities
  ageFile = gen: {
    private = "${storage}/${gen.hostAgePrivate}";
    public = gen.hostAgePublic hostName;
  };
  sshFiles = gen:
    lib.zipListsWith (key: public: key // {private = "${storage}/${key.path}";} // {inherit public;})
    gen.hostSshPrivate (gen.hostSshPublic hostName);
  filesOf = gen: lib.unique ([(ageFile gen)] ++ map (k: {inherit (k) private public;}) (sshFiles gen));

  inherit (identities) current next active;
  held = [current] ++ lib.optional rotation.active next;
in {
  imports = [
    flake.inputs.agenix.nixosModules.default
    flake.inputs.agenix-rekey.nixosModules.default
    (flake + /secrets)
  ];

  # 32-byte hex imported from QR code
  # > import-id
  age.secrets.hex.rekeyFile = flake + /secrets/hex.age;

  # `nixos rotation` reads this token to confirm a host is ready for the next phase.
  system.activationScripts.identity-rotation-ready = lib.mkIf (!config.identityRotation.active) ''
    rm -rf /run/identity-rotation
  '';

  systemd.services.identity-rotation-ready = lib.mkIf config.identityRotation.active {
    description = "Report readiness for the ${rotation.phase} identity rotation phase";
    wantedBy = ["multi-user.target"];
    after = ["sshed.service"];
    requires = ["sshed.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = [perSystem.self.derive perSystem.self.sshed pkgs.coreutils];
    script = let
      token = "${rotation.phase} ${builtins.hashFile "sha256" (flake + /secrets/rotation/next/hex.age)}";
      nextAge = ageFile next;
    in
      # bash
      ''
        rm -f /run/identity-rotation/ready
        # Prepare: the next age identity was pushed (nixos rotation push).
        # Until then the host is waiting, not failed: push restarts this unit.
        ${lib.optionalString (!rotation.useNext) ''
          if [[ ! -e ${nextAge.private} ]]; then
            echo "Waiting for nixos rotation push"
            exit 0
          fi
        ''}
        sshed verify-pair ${nextAge.private} ${nextAge.public}
        ${lib.optionalString rotation.useNext ''
          # Switch: the next host keys and machine ID derive from the next root.
          ${lib.concatMapStrings (k: ''
            sshed verify-pair ${k.private} ${k.public}
          '') (sshFiles next)}
          if [[ $(readlink -f /run/booted-system) != "$(readlink -f /run/current-system)" ]]; then
            echo "Reboot into this generation to verify the next identity" >&2
            exit 1
          fi
          if [[ $(</etc/machine-id) != "$(${next.derive "host" hostName "machine-id"} <${config.identityRotation.nextHexPath})" ]]; then
            echo "The next machine ID is not active" >&2
            exit 1
          fi
        ''}
        mkdir -p /run/identity-rotation
        printf '%s\n' ${lib.escapeShellArg token} >/run/identity-rotation/ready
      '';
  };

  # After finalize, promote next identities that match the new public files,
  # leaving a .next link so a rollback to the switch generation still finds
  # them (`nixos rotation retire` removes the links), and delete identities
  # pushed for a rotation that was abandoned. This runs before agenix
  # decrypts, since the promoted age identity is the one it needs.
  system.activationScripts.identity-promote = lib.mkIf (!rotation.active) {
    deps = ["specialfs"];
    text = let
      # The same names as the current scheme's with a .next suffix, once the
      # current and next schemes agree.
      promotable = lib.optionals (current.scheme == next.scheme) (lib.zipListsWith (c: n: {
        current = c.private;
        public = c.public;
        next = n.private;
      }) (filesOf current) (filesOf next));
      stale = lib.subtractLists (map (p: p.next) promotable) (map (f: f.private) (filesOf next));
      text =
        # bash
        ''
          ${lib.concatMapStrings (p: ''
              if [[ -f ${p.next} && ! -L ${p.next} ]]; then
                if sshed verify-pair ${p.next} ${p.public} >/dev/null; then
                  sshed verify-pair ${p.current} ${p.public} >/dev/null 2>&1 ||
                    mv -f ${p.next} ${p.current}
                  ln -sfn "$(basename ${p.current})" ${p.next}
                else
                  rm -f ${p.next}
                fi
              fi
              [[ -L ${p.next} ]] || rm -f ${p.next}.pub
            '')
            promotable}
          rm -f ${lib.concatMapStringsSep " " (f: "${f} ${f}.pub") stale}
        '';
    in "${perSystem.self.mkScript {
      inherit text;
      path = [perSystem.self.sshed];
    }}";
  };
  system.activationScripts.agenixInstall.deps = lib.mkIf (!rotation.active) ["identity-promote"];

  # Host identities under /mnt/main/storage, and /etc/machine-id
  system.activationScripts.etc.text = let
    inherit (config.identityRotation) currentHexPath nextHexPath hexPath;
    path = [perSystem.self.derive perSystem.self.sshed];
    writeKeys = gen: root:
      lib.concatMapStrings (k:
        identities.writePrivate pkgs {
          inherit gen root;
          inherit (k) slot;
          kind = "host";
          subject = hostName;
          path = k.private;
          public = k.public;
        })
      (sshFiles gen);

    text =
      # bash
      ''
        # Copy public host identities from this repo next to their private files
        ${lib.concatMapStrings (f: ''
          mkdir -p "$(dirname ${f.private})"
          cat ${f.public} >${f.private}.pub
          chmod 644 ${f.private}.pub
        '') (lib.concatMap filesOf held)}
      ''
      + lib.optionalString (current.scheme == 1)
      # bash
      ''
        # Scheme 1: the received SSH host key (even if an empty file) must exist
        touch ${(ageFile current).private}
        chmod 600 ${(ageFile current).private}
      ''
      + lib.optionalString (current.scheme != 1)
      # bash
      ''
        # Derive the SSH host keys from the decrypted root
        if [[ -f ${currentHexPath} ]]; then
          ${writeKeys current currentHexPath}
        fi
      ''
      + lib.optionalString (nextHexPath != null)
      # bash
      ''
        # Switch: derive the next SSH host keys from the next root
        test -f ${nextHexPath}
        ${writeKeys next nextHexPath}
      ''
      +
      # bash
      ''
        # Derive machine id from decrypted hex (if agenix decrypting)
        echo 00000000000000000000000000000000 >/etc/machine-id
        [[ -f ${hexPath} ]] && ${active.derive "host" hostName "machine-id"} <${hexPath} >/etc/machine-id
        chmod 444 /etc/machine-id
      '';
  in
    lib.mkAfter "${perSystem.self.mkScript {inherit path text;}}";

  services.openssh = let
    keysOf = gen:
      map (k: {
        path = k.private;
        inherit (k) type;
      }) (sshFiles gen);
    # Next keys exist only once the host has switched; sshd uses the first
    # key of each type, so the switched generation's keys come first.
    derived =
      if rotation.useNext
      then keysOf next ++ keysOf current
      else keysOf current;
  in {
    hostKeys =
      derived
      ++ lib.optional (current.scheme == 1) {
        # rsa automatically generated
        path = "${storage}/etc/ssh/ssh_host_rsa_key";
        type = "rsa";
        bits = 4096;
      };
    # Derived keys only: a generated key would never match the repository.
    generateHostKeys = active.scheme == 1;
  };

  # Helps bootstrap a new system with its expected age identity
  # When needed, listens on port 12345 for it to be sent via netcat
  # Also updates the /etc/issue with the command required
  systemd.services.sshed = {
    description = "Verify and/or receive the host age identity via sshed receive";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    before = ["sshd.service"];
    requiredBy = ["sshd.service"];
    serviceConfig.Type = "oneshot";
    path = [
      perSystem.self.sshed
      perSystem.self.ipaddr
      pkgs.hostname
      pkgs.systemd
    ];
    script = let
      # The identity this generation decrypts with: the next one once switched
      identity = ageFile active;
      sender =
        if rotation.useNext
        then "nixos rotation push $(hostname)"
        else "sshed send $(hostname) $(ipaddr lan)";
    in ''
      # Verify private identity matches public identity
      if ! sshed verify-pair ${identity.private} ${identity.public}; then

        # Wait for IP and hostname to be available
        while [[ -z "$(ipaddr lan)" ]]; do sleep 1; done
        while [[ -z "$(hostname)" ]]; do sleep 1; done

        # Append issue with sshed send command including IP address
        rm /etc/issue && cp /etc/static/issue /etc/issue
        echo "Host identity INVALID" | tee -a /etc/issue
        echo "Send the missing host identity from another computer with the following command:" >>/etc/issue
        echo -e "\n> ${sender}\n" >>/etc/issue

        # Wait for the identity to be received and then reboot
        sshed receive ${identity.private} ${identity.public}
        systemctl reboot

      fi

      echo "Host identity VALID"
    '';
  };

  # These packages should be available to the whole system
  environment.systemPackages = [
    perSystem.agenix-rekey.default
    perSystem.self.derive
    perSystem.self.ipaddr
    perSystem.self.sshed
    pkgs.curl
    pkgs.iproute2
    pkgs.netcat
    pkgs.openssh
  ];
}
