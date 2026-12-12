# programs.codex.enable = true;
{
  config,
  lib,
  perSystem,
  ...
}: {
  config = lib.mkIf config.programs.codex.enable {
    programs.codex.package = lib.mkDefault perSystem.llm-agents.codex;

    # Keep Codex and june harness apply on the same writable home, even with XDG defaults enabled.
    home.sessionVariables.CODEX_HOME = lib.mkForce "${config.home.homeDirectory}/.codex";
    persist.storage.directories = [
      {
        directory = ".codex";
        mode = "0700";
      }
    ];
    # June's numbered logins (codex1, codex2, ...) run Codex from here, since she holds the codex name in ~/.local/bin.
    home.file.".local/libexec/june/codex" = lib.mkIf (config.programs.june.accounts.enable or false) {
      source = lib.getExe config.programs.codex.package;
    };
  };
}
