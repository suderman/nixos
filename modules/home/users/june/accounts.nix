{
  config,
  lib,
  ...
}: {
  # June reads, searches, and drafts Jon's mail and keeps his calendars and
  # contacts, with his accounts. Drafts sync to his Drafts folders through
  # mbsync; she does not send. Enabled per host with accounts.enable.
  imports = [../jon/accounts];

  # No mail client and no msmtp: nothing on her side is set up to send.
  config = lib.mkIf config.accounts.enable {
    programs.neomutt.enable = lib.mkForce false;
    programs.msmtp.enable = lib.mkForce false;
    accounts.email.accounts = lib.genAttrs ["suderman" "nonfiction"] (_: {
      neomutt.enable = lib.mkForce false;
      msmtp.enable = lib.mkForce false;
    });
  };
}
