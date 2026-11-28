# The Pi package's own patches: codemode's Node worker runs, and the clipboard goes to Herdr over OSC 52.
{
  pkgs,
  perSystem,
  ...
}:
pkgs.runCommand "pi-package-check" {} ''
  export HOME="$TMPDIR"
  ${pkgs.bash}/bin/bash ${./test-codemode} ${perSystem.self.pi}
  ${pkgs.bash}/bin/bash ${./test-clipboard} ${perSystem.self.pi}
  touch "$out"
''
