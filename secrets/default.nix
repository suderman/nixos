{
  config,
  flake,
  lib,
  ...
}: let
  inherit (flake.lib) identityRotation;
  identities = flake.lib.identities.at flake;
  isHome = builtins.hasAttr "home" config;
  hostName = config.networking.hostName;
  username = config.home.username or "";

  # Public key that generated ciphertext is encrypted to: the user's age
  # recipient for Home Manager, the host's for NixOS, else the master.
  recipientFor = gen: let
    userPub = gen.userAgePublic username;
    hostPub = gen.hostAgePublic hostName;
  in
    if builtins.pathExists userPub
    then userPub
    else if builtins.pathExists hostPub
    then hostPub
    else flake + /secrets/id_age.pub${gen.suffix};
  currentPub = recipientFor identities.current;
  nextPub = recipientFor identities.next;

  # Targets rotate when prepare has written their next public key
  rotating = identityRotation.active && builtins.pathExists nextPub;
  useNext = rotating && identityRotation.useNext;

  # Age identity that decrypts this target's ciphertext
  identityFor = gen:
    if isHome
    then "${config.home.homeDirectory}/.config/age/id_age${gen.suffix}"
    else "${config.persist.storage.path}/${gen.hostAgePrivate}";
in {
  options.identityRotation = {
    active = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      description = "Whether this target holds both key generations during a rotation";
    };
    currentHexPath = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      readOnly = true;
      description = "Decrypted current fleet root on NixOS targets";
    };
    nextHexPath = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      readOnly = true;
      description = "Decrypted next fleet root on NixOS targets in the switch phase";
    };
    hexPath = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      readOnly = true;
      description = "Selected fleet root for derived machine IDs and credentials";
    };
  };

  config = {
    identityRotation = rec {
      active = rotating;
      currentHexPath =
        if isHome
        then null
        else config.age.secrets.hex.path;
      # The next root reaches hosts only once they switch, encrypted to their
      # next (post-quantum) recipient; in prepare they hold only the pushed
      # next age identity.
      nextHexPath =
        if useNext && !isHome
        then config.age.secrets.hex-next.path
        else null;
      hexPath =
        if useNext && !isHome
        then nextHexPath
        else currentHexPath;
    };

    # https://github.com/ryantm/agenix
    age = {
      # List of recipient keys (age or ssh) used to decrypt secrets
      # Never a hybrid SSH key: age cannot read one and would fail every secret.
      identityPaths =
        [(identityFor identities.current)]
        ++ lib.optional rotating (identityFor identities.next);

      secrets = lib.optionalAttrs (useNext && !isHome) {
        hex-next.rekeyFile = flake + /secrets/rotation/next/hex.age;
      };

      # Directory where secrets are symlinked to by default
      secretsDir =
        if isHome
        then "/run/user/${toString config.home.uid}/agenix"
        else "/run/agenix";

      # https://github.com/oddlama/agenix-rekey
      rekey = let
        target =
          if isHome
          then "home/${hostName}-${username}"
          else "nixos/${hostName}";
      in {
        # Master identity decrypted to /tmp/id_age for rekeying
        # > agenix unlock
        masterIdentities = [/tmp/id_age /tmp/id_age_];

        # Public ssh host key or user age identity derived from 32-byte hex
        # > nixos generate
        hostPubkey = builtins.readFile (
          if useNext
          then nextPub
          else currentPub
        );

        storageMode = "local";
        localStorageDir = flake + /secrets/${target};
        generatedSecretsDir = flake + /secrets/${target};
      };
    };
  };
}
