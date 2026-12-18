{
  nixpkgs.overlays = [
    (_final: prev: {
      pipx = prev.python3.pkgs.toPythonApplication (
        prev.python3.pkgs.pipx.overridePythonAttrs (_: {
          doCheck = false;
        })
      );
    })
  ];
}
