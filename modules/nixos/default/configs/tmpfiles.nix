{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types unique;
  entries = mkOption {
    type = with types; listOf (either str attrs);
    default = [];
  };

  toMode = mode: let
    value = toString mode;
  in
    if builtins.stringLength value == 3
    then "0${value}"
    else value;
  toText = text: lib.trim (builtins.replaceStrings ["\\" "\n" "\t"] ["\\\\" "\\n" "\\t"] (toString text));

  # Home Manager uses the same rules with home-relative targets and user ownership.
  mkRules = cfg: {
    prefix ? "",
    defaultUser ? "root",
    defaultGroup ? null,
  }: let
    rule = kind: entry: let
      attrs =
        if builtins.isString entry
        then {target = entry;}
        else entry;
      target = prefix + toString attrs.target;
      user = attrs.user or defaultUser;
      group = attrs.group or (lib.defaultTo user defaultGroup);
      fields = "${target} ${toMode (attrs.mode or "0775")} ${toString user} ${toString group} -";
    in
      if kind == "L+"
      then "L+ ${target} - - - - ${toString (attrs.source or "/dev/null")}"
      else if toString (attrs.source or "-") != "-"
      then "C+ ${fields} ${toString attrs.source}"
      else if kind == "d"
      then "d ${fields} -"
      else if (attrs.text or "-") != "-"
      then lib.trim "f+ ${fields} ${toText attrs.text}"
      else "f ${fields}";
  in
    map (rule "d") (unique cfg.directories)
    ++ map (rule "f") (unique cfg.files)
    ++ map (rule "L+") (unique cfg.symlinks);
in {
  options.tmpfiles = {
    lib = mkOption {
      type = types.anything;
      readOnly = true;
      default = {
        inherit mkRules toMode toText;
        inherit (lib) trim;
      };
    };
    directories = entries;
    files = entries;
    symlinks = entries;
  };

  config.systemd.tmpfiles.rules = mkRules config.tmpfiles {};
}
