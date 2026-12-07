{flake, ...}: let
  # `openssh.authorizedUsers` names fleet users whose derived primary keys may
  # log in; lib/identities.nix picks the files for the current scheme and,
  # during a rotation, the next one. Other keys go in authorizedKeys as usual.
  rotationAuthorizedKeys = user: let
    authorizedKeys = user.openssh.authorizedKeys or {};
  in
    authorizedKeys
    // {
      keyFiles =
        (authorizedKeys.keyFiles or [])
        ++ flake.lib.identities.authorizedKeyFiles (user.openssh.authorizedUsers or []);
    };
in
  flake.lib.genAttrs ../users (
    dir: let
      user = import ../users/${dir};
    in
      user
      // (
        # Special case for root user
        if dir == "root"
        then rec {
          name = "root";
          uid = 0;
          description = "System administrator";
          isSystemUser = true;
          isNormalUser = false;
          linger = false;
          openssh = {
            authorizedKeys = rotationAuthorizedKeys user;
            authorizedPrincipals = user.openssh.authorizedPrincipals or [];
          };

          # Normal users with custom defaults
        }
        else rec {
          name = user.name or dir;
          uid = user.uid or null;
          description = user.description or name;
          isSystemUser = user.isSystemUser or false;
          isNormalUser = ! isSystemUser;
          useDefaultShell = user.useDefaultShell or true;
          linger = user.linger or true;
          openssh = {
            authorizedKeys = rotationAuthorizedKeys user;
            authorizedPrincipals = user.openssh.authorizedPrincipals or [];
          };
        }
      )
  )
