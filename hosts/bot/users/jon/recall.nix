{
  # Recall, moved here from kit on 2026-12-09: the archive, nightly journal,
  # chat refresh and live capture, beside June, who answers from it. The
  # BlueBubbles tunnel signs with ~/.ssh/id_rsa, since the keyring stays locked.
  services.recall = {
    enable = true;
    bluebubbles.enable = true;
    telegram.enable = true;
    gmessages.enable = true;
    refresh.enable = true;
    nightly = {
      enable = true;
      author = "Jon Suderman";
    };
  };
}
