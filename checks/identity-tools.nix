{
  pkgs,
  perSystem,
  flake,
  ...
}: let
  # The public file table of lib/identities.nix, as `derive files` prints it
  filesFor = scheme: let
    n = flake.lib.identities.names.${toString scheme};
    line = k: "${k.name}.pub ${k.slot}";
    hostSsh = "${(builtins.head n.hostSsh).name}.pub";
  in {
    host = map line n.hostSsh ++ pkgs.lib.optional (n.hostAgePublic != hostSsh) "${n.hostAgePublic} age";
    user = map line n.userSsh ++ ["id_age.pub age"];
    host-age = ["${n.hostAge} age"];
  };
  expectedFiles = pkgs.writeText "identity-files" (pkgs.lib.concatMapStrings (scheme: let
    f = filesFor scheme;
  in ''
    ${toString scheme} host
    ${pkgs.lib.concatLines f.host}${toString scheme} user
    ${pkgs.lib.concatLines f.user}${toString scheme} host-age
    ${pkgs.lib.concatLines f.host-age}'') [2]);
in
  pkgs.runCommand "identity-tools-check" {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.jq
      pkgs.python3
      # The deployed age, OpenSSH and OpenSSL, for the derivation vectors.
      pkgs.age
      pkgs.openssh
      pkgs.openssl
      perSystem.self.derive
      perSystem.self.nixos
      perSystem.self.sshed
    ];
    DERIVE_BIN = "${perSystem.self.derive}/bin/derive";
    AGENIX_SCRIPT = ../packages/agenix/agenix.sh;
    NIXOS_SCRIPT = ../packages/nixos/nixos.sh;
    SSHED_BIN = "${perSystem.self.sshed}/bin/sshed";
    BASH_BIN = "${pkgs.bash}/bin/bash";
    REAL_MV = "${pkgs.coreutils}/bin/mv";
    NSS_WRAPPER_LIB = "${pkgs.nss_wrapper}/lib/libnss_wrapper.so";
  } ''
    bash -n ${../packages/agenix/agenix.sh}
    bash -n ${../packages/derive/derive.sh}
    bash -n ${../packages/nixos/nixos.sh}
    bash -n ${../packages/sshed/sshed.sh}
    PYTHONPYCACHEPREFIX="$TMPDIR/pycache" python3 -m py_compile ${../packages/derive/hex.py}
    PYTHONPYCACHEPREFIX="$TMPDIR/pycache" python3 -m py_compile ${../packages/derive/v2.py}
    bash ${../packages/derive/test.sh}
    bash ${../packages/agenix/test.sh}
    bash ${../packages/nixos/test.sh}
    bash ${../packages/sshed/test.sh}
    # derive files and lib/identities.nix name the same files
    for scheme in 2; do
      for kind in host user host-age; do
        echo "$scheme $kind"
        derive files "$scheme" "$kind"
      done
    done | diff ${expectedFiles} -
    PRJ_ROOT=${../.} ${perSystem.self.nixos}/bin/nixos rotation status |
      grep -q 'Rotation phase: idle'
    touch "$out"
  ''
