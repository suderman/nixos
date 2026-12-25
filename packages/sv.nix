{perSystem, ...}:
perSystem.self.mkScript {
  name = "sv";
  text =
    # bash
    ''
      # Resemble sv command from runit
      scope=()
      [[ $EUID -eq 0 ]] || scope=(--user)

      if [[ "''${1-}" == "log" ]]; then

        # Follow logs
        if [[ "''${2-}" == "-f" ]]; then
          if [[ -z "''${3-}" ]]; then
            journalctl "''${scope[@]}" -f
          else
            journalctl "''${scope[@]}" -fu "''${@:3}"
          fi

        # All logs
        else
          if [[ -z "''${2-}" ]]; then
            journalctl "''${scope[@]}"
          else
            journalctl "''${scope[@]}" -u "''${@:2}"
          fi
        fi

      # Control units
      else
        systemctl "''${scope[@]}" "$@"
      fi
    '';
}
