{
  config,
  flake,
  lib,
  ...
}: {
  imports = [
    flake.inputs.agenix.homeManagerModules.default
    flake.inputs.agenix-rekey.homeManagerModules.default
    (flake + /secrets)
  ];

  # Keep the one-shot active only when Agenix generates the unit.
  systemd.user.services = lib.mkIf (config.age.secrets != {}) {
    agenix.Service.RemainAfterExit = true;
  };
}
