# Names, schemes and trust sets of the identities derived from the fleet root.
# `derive id SCHEME KIND SUBJECT SLOT` derives each item; secrets/README.md
# documents the schemes. Every consumer takes file names from here, so a
# scheme change is one table, not a search through modules.
{
  flake,
  lib,
  ...
}: let
  rotation = import ./identityRotation.nix {inherit lib;};
  state = builtins.fromJSON (builtins.readFile ../secrets/rotation/state.json);

  # File names by scheme. Public files live in hosts/<host>/ and users/<user>/;
  # host private files live under the persistent storage path.
  names = {
    "1" = {
      # Ed25519 SSH keys; the host age identity is the SSH host key.
      hostSsh = [
        {
          name = "ssh_host_ed25519_key";
          slot = "ssh";
          type = "ed25519";
        }
      ];
      hostAge = "etc/ssh/ssh_host_ed25519_key";
      hostAgePublic = "ssh_host_ed25519_key.pub";
      userSsh = [
        {
          name = "id_ed25519";
          slot = "ssh";
        }
      ];
    };
    "2" = {
      # Hybrid primary keys, Ed25519 legacy keys, post-quantum age identities.
      hostSsh = [
        {
          name = "ssh_host_key";
          slot = "ssh";
          type = "mldsa44-ed25519";
        }
        {
          name = "ssh_host_legacy_key";
          slot = "ssh-legacy";
          type = "ed25519";
        }
      ];
      hostAge = "etc/age/identity";
      hostAgePublic = "age.pub";
      userSsh = [
        {
          name = "id_primary";
          slot = "ssh";
        }
        {
          name = "id_legacy";
          slot = "ssh-legacy";
        }
      ];
    };
  };

  generation = root: scheme: suffix: let
    n = names.${toString scheme};
  in {
    inherit scheme suffix;
    inherit (n) hostSsh userSsh;

    # `derive id` arguments for this generation, ready for a shell line.
    derive = kind: subject: slot: "derive id ${toString scheme} ${kind} ${lib.escapeShellArg subject} ${slot}";

    # Names of the primary public files, for finding hosts and users
    hostPrimaryPublicName = "${(builtins.head n.hostSsh).name}.pub${suffix}";
    userPrimaryPublicName = "${(builtins.head n.userSsh).name}.pub${suffix}";

    # Repository public files
    hostSshPublic = host: map (k: root + /hosts/${host}/${k.name}.pub${suffix}) n.hostSsh;
    hostAgePublic = host: root + /hosts/${host}/${n.hostAgePublic}${suffix};
    userSshPublic = user: map (k: root + /users/${user}/${k.name}.pub${suffix}) n.userSsh;
    userPrimaryPublic = user: root + /users/${user}/${(builtins.head n.userSsh).name}.pub${suffix};
    # Ed25519 key for services without hybrid support (scheme 1: the primary)
    userLegacyPublic = user: root + /users/${user}/${(lib.last n.userSsh).name}.pub${suffix};
    userLegacy = lib.last n.userSsh;
    userPrimary = builtins.head n.userSsh;
    userAgePublic = user: root + /users/${user}/id_age.pub${suffix};

    # Host private files, relative to the persistent storage path
    hostSshPrivate = map (k: k // {path = "etc/ssh/${k.name}${suffix}";}) n.hostSsh;
    hostAgePrivate = "${n.hostAge}${suffix}";

    # User private files, relative to the home directory
    userSshPrivate = map (k: k // {path = ".ssh/${k.name}${suffix}";}) n.userSsh;
  };

  # Everything below reads public files from `root`, the repository a module
  # sees as `flake`, so a test flake with fixture keys works unchanged.
  at = root: rec {
  # Scheme of the root in secrets/hex.age; `nixos rotation finalize` advances it.
  scheme = root.derivationScheme or flake.derivationScheme;
  # Scheme of the next root during a rotation
  nextScheme = state.nextScheme or 2;

  current = generation root scheme "";
  next = generation root nextScheme ".next";
  # The generation activation derives from: the next one once switched
  active =
    if rotation.useNext
    then next
    else current;

  # Generations every host holds and trusts
  held = [current] ++ lib.optional rotation.active next;

  # Host SSH keys clients accept. At rest only the primary key of the current
  # scheme, so a stale legacy key can never win; during a rotation both
  # generations, legacy keys included, since sshd picks one key per type.
  knownHostKeyFiles = host:
    if rotation.active
    then lib.concatMap (g: g.hostSshPublic host) held
    else [(builtins.head (current.hostSshPublic host))];

  # User keys fleet hosts accept: primary keys only, never legacy ones.
  authorizedKeyFiles = users: lib.concatMap (u: map (g: g.userPrimaryPublic u) held) users;

  # Pin the host key algorithm once only hybrid host keys are trusted.
  pinHostKeyAlgorithm = scheme == 2 && !rotation.active;

  # Bash that derives one private identity from a decrypted root into `path`
  # and keeps it only if it matches the public file `public`, which must be
  # in place already. With `passphraseFile`, the SSH key is encrypted to that
  # passphrase through ssh-keygen's askpass, so it never reaches argv. Needs
  # derive and sshed on PATH.
  writePrivate = pkgs: {
    gen,
    kind,
    subject,
    slot,
    root,
    path,
    public,
    passphraseFile ? null,
  }: let
    askpass = pkgs.writeShellScript "identity-askpass" ''exec cat "$IDENTITY_PASSPHRASE_FILE"'';
    encrypt = lib.optionalString (passphraseFile != null) ''
       &&
        IDENTITY_PASSPHRASE_FILE=${passphraseFile} SSH_ASKPASS=${askpass} SSH_ASKPASS_REQUIRE=force \
          ${pkgs.util-linux}/bin/setsid -w ${pkgs.openssh}/bin/ssh-keygen -q -p -P "" -f "$identity_tmp" \
          </dev/null >/dev/null'';
  in
    # bash
    ''
      identity_tmp="$(umask 077 && mktemp ${path}.tmp.XXXXXX)"
      if ${gen.derive kind subject slot} <${root} >"$identity_tmp" &&
        sshed verify-pair "$identity_tmp" ${public} >/dev/null${encrypt}; then
        mv -f "$identity_tmp" ${path}
      else
        rm -f "$identity_tmp" ${path}
        echo "Derived ${path} does not match ${public}" >&2
      fi
    '';
  };
in
  at flake // {inherit at names;}
