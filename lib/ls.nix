# List importable modules, directories first. With asPath = false, return
# directory names and filenames instead of paths to the matching files.
{lib, ...}: x: let
  inherit (builtins) attrNames concatMap elem filter pathExists;
  list = {
    path,
    dirsWith ? ["default.nix"],
    dirsExcept ? ["user"],
    filesExcept ? ["flake.nix" "default.nix" "configuration.nix" "home-configuration.nix"],
    asPath ? true,
  }: let
    entries = builtins.readDir path;
    visible = filter (name: !lib.hasPrefix "." name) (attrNames entries);
    dirs = filter (name: entries.${name} == "directory" && !elem name dirsExcept) visible;
    files = filter (name: entries.${name} == "regular" && lib.hasSuffix ".nix" name && !elem name filesExcept) visible;
    matches = dir:
      map (file:
        if asPath
        then path + "/${dir}/${file}"
        else dir)
      (filter (file: pathExists (path + "/${dir}/${file}")) dirsWith);
  in
    if !pathExists path
    then []
    else if lib.hasSuffix ".nix" path
    then [path]
    else
      lib.unique (
        lib.optionals (dirsWith != false) (concatMap matches dirs)
        ++ lib.optionals (filesExcept != false) (map (file:
          if asPath
          then path + "/${file}"
          else file)
        files)
      );
in
  if builtins.isPath x
  then list {path = x;}
  else if builtins.isAttrs x
  then list x
  else []
