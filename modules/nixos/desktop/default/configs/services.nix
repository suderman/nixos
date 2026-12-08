{
  config,
  lib,
  ...
}: {
  # App Store
  services.flatpak.enable = true;

  # No unexpected reboots shortly after waking up the laptop/desktop
  system.autoUpgrade.allowReboot = false;

  # Desktop users linger, so their user manager starts at boot, long before
  # the display manager unlocks the login keyring. A gcr-ssh-agent started
  # then would D-Bus activate a locked keyring the login can no longer unlock,
  # and every unlock attempt would hang. Start it with the graphical session;
  # before login, SSH clients find no agent and fail at once.
  systemd.user = lib.mkIf config.services.gnome.gcr-ssh-agent.enable {
    sockets.gcr-ssh-agent = {
      wantedBy = lib.mkForce ["graphical-session.target"];
      partOf = ["graphical-session.target"];
      after = ["gnome-keyring-start.service"];
    };
    services.gcr-ssh-agent = {
      wantedBy = lib.mkForce [];
      partOf = ["graphical-session.target"];
    };
  };
}
