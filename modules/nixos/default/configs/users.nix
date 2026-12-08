{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}: let
  inherit (lib) concatMapStrings mkAfter optionalString;
  inherit (perSystem.self) mkScript;
  identities = flake.lib.identities.at flake;
  rotation = flake.lib.identityRotation // {inherit (config.identityRotation) active;};
  inherit (config.identityRotation) currentHexPath hexPath nextHexPath;

  # User names with home-manager config
  userNames = builtins.attrNames (config.home-manager.users or {});

  # All users in this configuration including root
  everyone = userNames ++ ["root"];

  # Password encrypted with age identity
  passwordOf = name: config.age.secrets."${name}-password".path;

  # Write SSH keys to each ~/.ssh directory and age identities to
  # ~/.config/age, derived from the root of each generation held.
  userIdentities = let
    perUser = userName: let
      user = config.users.users.${userName};
      sshDir = "${user.home}/.ssh";
      ageDir = "${user.home}/.config/age";

      # One generation's identities: public files from the repository, and
      # private ones derived from that generation's root when it is here.
      identitiesOf = gen: root: let
        age = {
          private = "${ageDir}/id_age${gen.suffix}";
          public = gen.userAgePublic userName;
        };
        ssh =
          lib.zipListsWith (k: public: {
            inherit (k) slot;
            inherit public;
            private = "${user.home}/${k.path}";
          })
          gen.userSshPrivate (gen.userSshPublic userName);
        write = f: extra:
          identities.writePrivate pkgs ({
              inherit gen root;
              inherit (f) slot;
              kind = "user";
              subject = userName;
              path = f.private;
              public = "${f.private}.pub";
            }
            // extra);
      in
        # bash
        ''
          cat ${age.public} >${age.private}.pub
          ${concatMapStrings (f: ''
              cat ${f.public} >${f.private}.pub
            '')
            ssh}
          ${optionalString (root != null) ''
            if [[ -f ${root} ]]; then
              ${write (age // {slot = "age";}) {}}
              ${concatMapStrings (f: write f {passphraseFile = passwordOf userName;}) ssh}
            fi
          ''}
        '';
      # Files of the next generation, removed once a rotation ends
      nextFiles = let
        gen = identities.next;
      in
        ["${ageDir}/id_age${gen.suffix}"] ++ map (k: "${user.home}/${k.path}") gen.userSshPrivate;
    in
      # bash
      ''
        install -o ${user.name} -g ${user.group} -m 700 -d ${dirOf ageDir} ${ageDir}
        install -o ${user.name} -g ${user.group} -m 700 -d ${sshDir}

        ${identitiesOf identities.current currentHexPath}
        ${optionalString rotation.active (identitiesOf identities.next nextHexPath)}
        ${optionalString (!rotation.active) ''
          rm -f ${lib.concatMapStringsSep " " (f: "${f} ${f}.pub") nextFiles}
        ''}

        # Ensure proper permissions and ownership
        for file in ${ageDir}/id_age* ${sshDir}/id_*; do
          [[ -f $file ]] || continue
          case "$file" in
          *.pub) chmod 644 "$file" ;;
          *) chmod 600 "$file" ;;
          esac
        done
        chown -R ${user.name}:${user.group} ${ageDir} ${sshDir}
      '';

    text = concatMapStrings perUser everyone;
    path = [perSystem.self.derive perSystem.self.sshed];
  in
    mkScript {inherit text path;};
in {
  # Update users with details found in flake.users
  users.users = let
    # Filter list of groups to only those which exist
    ifTheyExist = groups:
      builtins.filter
      (group: builtins.hasAttr group config.users.groups)
      groups;

    # Get a user by name from the flake
    flakeUser = name: rec {
      inherit name;
      user = flake.users."${name}" or {};
      openssh = user.openssh or {};
      extraGroups = (user.extraGroups or []) ++ ifTheyExist ["media" "photos"];
    };

    # Each user account found in flake.users
    userAccounts = lib.genAttrs userNames (name: let
      u = flakeUser name;
    in
      u.user
      // {
        inherit (u) extraGroups openssh;
        hashedPasswordFile =
          if config.users.users."${u.name}".password == null
          then "/run/user/${u.name}"
          else null; # generated in activation script
      });

    # Special case for flake.users.root
    rootAccount = let
      u = flakeUser "root";
    in {
      "${u.name}" =
        u.user
        // {
          inherit (u) openssh;
          hashedPasswordFile =
            if config.users.users."${u.name}".password == null
            then "/run/user/${u.name}"
            else null; # generated in activation script
        };
    };
  in
    userAccounts // rootAccount;

  # Disallow modifying users outside of this config
  users.mutableUsers = false;

  # Everybody can use zsh
  users.defaultUserShell = pkgs.zsh;
  programs.zsh.enable = true;

  # Allow local agents running as Jon, and June on her own host, to rebuild
  # without an interactive prompt.
  security.sudo.extraRules = let
    users = builtins.filter (name: builtins.elem name userNames) ["jon" "june"];
  in
    lib.optional (users != []) {
      inherit users;
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = ["NOPASSWD"];
        }
      ];
    };

  # Include all user password.age files as an agenix secret as user-password
  age.secrets =
    lib.genAttrs
    (map (userName: "${userName}-password") (builtins.attrNames flake.users))
    (secretName: let
      userName = lib.removeSuffix "-password" secretName;
    in {
      rekeyFile = flake + /users/${userName}/password.age;
    });

  # Hash user password & write SSH keys to each ~/.ssh directory
  system.activationScripts = {
    # Hash user password and save to /run/user
    agenixInstall.text = let
      perUser = userName:
      # bash
      ''
        # Hash user password and store as file in /run/user
        if [[ -f ${hexPath} ]]; then
          mkdir -p /run/user
          salt="$(${identities.active.derive "user" userName "password-salt"} <${hexPath})"
          mkpasswd -m sha-512 -S "$salt" --stdin <${passwordOf userName} \
          >/run/user/${userName}
          chmod 600 /run/user/${userName}
        fi
      '';

      text = concatMapStrings perUser everyone;
      path = [perSystem.self.derive pkgs.mkpasswd];
    in
      mkAfter "${mkScript {inherit text path;}}";

    users.text = mkAfter "${userIdentities}";
  };

  # Write the user identities again once local file systems are mounted:
  # activation at boot runs before the persistence bind mounts, such as
  # ~/.ssh, and the files it writes there end up hidden beneath them.
  systemd.services.user-identities = {
    description = "Write derived user identities";
    wantedBy = ["multi-user.target"];
    after = ["local-fs.target"];
    before = ["systemd-user-sessions.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = userIdentities;
    };
  };
}
