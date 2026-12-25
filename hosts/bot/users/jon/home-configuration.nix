{
  lib,
  flake,
  ...
}: {
  # June's always-on desktop, in my account: her files, repositories, and
  # browser sessions are mine, so she works as me here as she does on kit.
  imports =
    [
      flake.homeModules.default
      flake.homeModules.desktop.hyprland
      flake.homeModules.users.jon
    ]
    ++ flake.lib.ls ./.;
  home.stateVersion = "24.11";

  # bot, the always-on headless desktop beside June, is the one writer of these
  # synced files, so Syncthing sees one writer: the shared Emacs appearance,
  # the SSH hosts Termux reads from the synced profile, and the nightly archive
  # of old finished Org headings.
  programs.emacs.exportStyle = true;
  programs.ssh.exportHosts = true;
  programs.emacs.archiveOrg = true;
  # Then keep each archive.org to the current month (older months move to
  # archive/YYYY-MM.org) and empty trash.org entries after 30 days.
  programs.june.archives.enable = true;

  # Always on, so bot starts the nightly flake.lock workflow for every host.
  services.nixos-lock-dispatch.enable = true;

  # Nothing edits Emacs here, so follow its remote.
  programs.emacs.autoPull = true;

  # Only bot follows hc events for agent notices; its core adds the other
  # hosts where agents work.
  programs.june.notify.watch = true;
  services.herdr.machines = ["kit" "cog" "lux"];

  wayland.windowManager.hyprland.lua = {
    monitors = [
      {
        output = "HDMI-A-2"; # UGREEN dummy plug
        mode = "1920x1080@60";
      }
      {
        output = "HDMI-A-1"; # LESOWN touchscreen
        mode = "1024x600@59.82";
        position = "1920x0";
      }
    ];
    features.bot-displays =
      # lua
      ''
        for workspace = 1, 9 do
          hl.workspace_rule({ workspace = tostring(workspace), monitor = "HDMI-A-2", default = workspace == 1 })
        end
        hl.workspace_rule({ workspace = "name:kiosk", monitor = "HDMI-A-1", default = true })
        hl.device({ name = "tenizo-tenizo_r7series_tc", output = "HDMI-A-1" })

        -- The touchscreen is June's kiosk alone. Hyprland lists it first, so
        -- start the cursor (and focus) on the dummy plug, and open every
        -- window there whichever monitor has focus. June's kiosk window will
        -- need its own rule after this one, sending it to HDMI-A-1.
        hl.config({ cursor = { default_monitor = "HDMI-A-2" } })
        hl.window_rule({ name = "bot-main-monitor", match = { class = ".*" }, monitor = "HDMI-A-2" })
      '';
  };

  # Bar and notifications stay off the kiosk too.
  programs.waybar.settings.bar.output = ["HDMI-A-2"];
  services.mako.settings.output = "HDMI-A-2";

  # Reached remotely and always on: never lock or blank the screen.
  services.hypridle.enable = lib.mkForce false;

  # Browser fallback for devices without Moonlight
  services.wayvnc = {
    enable = true;
    output = "HDMI-A-2";
  };

  # Chromium Agent is the default browser here.
  programs.chromium.agentDefault = true;
  programs.chromium.agentKeepAlive = true;

  # My mail, calendars, and contacts, for drafting only: no mail client and no
  # msmtp, so nothing here is set up to send. Drafts reach my Drafts folders
  # through mbsync. kit keeps the snapshotted copy; this one refills from the
  # servers.
  accounts.enable = true;
  accounts.persist = "scratch";
  programs.neomutt.enable = lib.mkForce false;
  programs.msmtp.enable = lib.mkForce false;
  accounts.email.accounts = lib.genAttrs ["suderman" "nonfiction"] (_: {
    neomutt.enable = lib.mkForce false;
    msmtp.enable = lib.mkForce false;
  });

  # Org, media, and profile from my always-on devices. The data disk supplies
  # ~/data and ~/media as bind mounts (hosts/bot/configuration.nix), not
  # main-disk persistence; ~/media copies my backed-up media, so it is scratch.
  services.syncthing.enable = true;
  services.syncthing.deviceIds = lib.mkForce {
    kit = "ARS5AY4-HVAKVHE-5IIYPX5-DZORQBR-UHYYQIQ-ON7JMUI-2PPI5IS-EW3IKAZ";
    cog = "PPAG274-GPYIMXP-5CY62WF-B4QNQCP-5KWIT3Y-RG6OCJG-PRQDBP3-HW5VBQY";
    lux = "SZAA6CG-YRKTOWY-QLMU4LA-33VPG47-UQNVEMS-SS3TPGA-26KBCLS-WSJYDQU";
  };
  home.directories.DATA.persist = lib.mkForce null;
  home.directories.MEDIA.persist = lib.mkForce null;
  home.directories.GAMES.enable = lib.mkForce false;

  # Workers, each harness logged in on this desktop
  programs.agents.enable = true;
  programs.antigravity-cli.enable = true;
  programs.claude-code.enable = true;
  programs.codex.enable = true;
  programs.opencode.enable = true;
  programs.pi-coding-agent.enable = true;
  programs.herdr.enable = true;
  programs.june.accounts.enable = true;

  # Her dispatcher runs AUTO headings for bot here, beside her daemon. The
  # token from `june device add bot` is kept across the root reset as the
  # desktop module keeps its own.
  programs.june.dispatch.enable = true;
  programs.june.host.enable = true;
  persist.storage.directories = [
    {
      directory = ".local/state/june-desktop";
      mode = "0700";
    }
  ];

  # June's daemon, moved here from kit on 2026-12-09, with Telegram and the
  # listener the desktops, phone and runners reach as wss://june.bot/.
  programs.june = {
    daemon.enable = true;
    apiKeys = ./june-env.age;
    telegram.enable = true;
    remote.enable = true;
  };
}
