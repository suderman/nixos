{
  config,
  osConfig,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkIf mkOption types;
in {
  options.home.portOffset = mkOption {
    type = with types; nullOr int;
    default = let
      uid =
        if config.home.uid == null
        then 1000
        else config.home.uid;
    in
      if uid >= 1000
      then uid - 1000
      else 0;
    description = ''
      Calculated offset to be added to ports (uid - 1000)
    '';
  };

  options.home.localStorePath = lib.mkOption {
    type = with lib.types; listOf str;
    default = [];
    description = ''
      List of paths (relative to $HOME) whose Home Manager symlinks
      should be redirected to writable copies in ~/.local/store.
    '';
  };

  config = {
    home.uid = lib.mkDefault (osConfig.users.users.${config.home.username}.uid or null);

    # Add prioritized support for ~/bin and ~/.local/bin
    home.sessionPath = lib.mkBefore [
      "${config.home.homeDirectory}/bin"
      "${config.home.homeDirectory}/.local/bin"
    ];

    # Additional env variables
    home.sessionVariables = {
      # Accept agreements for unfree software (when installing imperatively)
      NIXPKGS_ALLOW_UNFREE = "1";
    };

    # Replace list of symlinks with real files
    home.activation = let
      store = "${config.home.homeDirectory}/.local/store";
      git = "${pkgs.git}/bin/git";
    in
      mkIf (config.home.localStorePath != []) {
        # Home Manager checks existing links before replacing them.
        localStoreRemove = lib.hm.dag.entryBefore ["checkLinkTargets"] ''run rm -rf "${store}"'';
        localStore =
          lib.hm.dag.entryAfter ["linkGeneration"]
          # bash
          ''
            run mkdir -p "${store}"
            for rel in ${lib.escapeShellArgs config.home.localStorePath}; do
              target="$HOME/$rel"
              if [ -L "$target" ]; then
                # Convert relative path to a flat filename: replace / with -
                writable="${store}/''${rel//\//-}"
                run cp -fL "$target" "$writable"
                run chmod u+w "$writable"
                run ln -sfT "$writable" "$target"
              fi
            done
            # Create a repo here to ease tracking changes with git diff
            run ${git} -C "${store}" init
            run ${git} -C "${store}" add .
            run ${git} -C "${store}" commit -m "activation"
          '';
      };
  };
}
