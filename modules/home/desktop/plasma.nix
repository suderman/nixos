{
  lib,
  flake,
  ...
}: {
  imports = [flake.homeModules.desktop.default];

  # Stock Breeze look and Plasma's own settings, not the Stylix theme
  stylix.autoEnable = false;

  # Plasma's Default Applications page writes mimeapps.list itself
  xdg.mimeApps.enable = lib.mkForce false;

  # Plasma keeps its settings in files scattered across these directories and
  # replaces them as it saves, so persist the directories whole rather than
  # listing files: a bind-mounted file silently drops Plasma's writes.
  persist.storage.directories = [
    ".config"
    ".local/share"
  ];

  persist.scratch.directories = [
    ".local/state"
    ".local/share/baloo" # file search index
  ];
}
