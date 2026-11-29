{lib, ...}: {
  # Extend accounts options
  options.accounts.enable = lib.options.mkEnableOption "accounts";

  # Keep one snapshotted copy of synced mail, calendars, and contacts; others
  # refill from the servers, so they persist as scratch.
  options.accounts.persist = lib.mkOption {
    type = lib.types.enum ["storage" "scratch"];
    default = "storage";
    description = "Persistence for synced mail, calendars, and contacts.";
  };
}
