{
  config,
  lib,
  ...
}: let
  cfg = config.programs.june;
in {
  # June's desktop client on Hyprland. June's own module (programs.june.desktop) runs it as a user service with its "June"
  # launcher entry; this adds the daemon's address from daemonHost, a place for the device token that survives the
  # root reset, and the binds. Tapping Alt (keyd's f13, XKB code 191) turns live June, small, on and off, whatever else
  # is open, her window included; Tab in her compose bar goes to the window, and Esc puts her away (what `june-desktop
  # cycle`, `talk` and `toggle` do is June's: desktop/shell.qml). While live June shows, a long press of Alt
  # (input.repeat_delay) has her listen, and the next tap sends what was said; Alt+Tab goes to her window from anywhere, and
  # Alt+Shift+Tab plays and pauses Workshop Radio.
  # Rofi takes the same key to switch modes, so the tap is let through while Rofi is open.
  config = lib.mkIf (cfg.enable && cfg.desktop.enable) {
    programs.june.desktop = {
      url = lib.mkIf (cfg.daemonHost != null) (lib.mkDefault "wss://june.${cfg.daemonHost}/");
      # The token from `june device add` on the daemon's host, copied here once; never in the store.
      tokenFile = lib.mkDefault "${config.home.homeDirectory}/.local/state/june-desktop/token";
    };

    persist.storage.directories = [
      {
        directory = ".local/state/june-desktop";
        mode = "0700";
      }
    ];

    wayland.windowManager.hyprland.lua.features.june =
      # lua
      ''
        -- A long press of Alt while live June shows has her listen (`june-desktop talk`). When Alt is let
        -- go keyd still sends its tap, which would send it at once, so that one tap is skipped; the next Alt press clears
        -- the skip, so a long press used as a modifier (no tap follows) never leaves it set. Elsewhere Alt is only Alt.
        local june_held = false
        local function june_showing()
          for _, layer in ipairs(hl.get_layers()) do
            if layer.namespace == "june-live" then
              return true
            end
          end
          return false
        end
        hl.bind("ALT_L", function()
          june_held = false
        end, { description = "June: a new Alt press", non_consuming = true, ignore_mods = true })
        hl.bind("ALT_L", function()
          if june_showing() then
            june_held = true
            hl.dispatch(hl.dsp.exec_cmd("june-desktop talk"))
          end
        end, { description = "June: hold Alt to speak to live June", long_press = true, non_consuming = true, ignore_mods = true })
        -- Alt+Tab, from anywhere: June's window (Super+Tab is the window switcher).
        hl.bind("ALT + TAB", function()
          hl.dispatch(hl.dsp.exec_cmd("june-desktop toggle"))
        end, { description = "June: her window" })
        -- Alt+Shift+Tab, from anywhere: Workshop Radio. It starts, and after that pauses and goes on; no window moves.
        hl.bind("ALT + SHIFT + TAB", function()
          hl.dispatch(hl.dsp.exec_cmd("june-desktop radio"))
        end, { description = "June: Workshop Radio, on, pause and go on" })
        hl.bind("code:191", function()
          for _, layer in ipairs(hl.get_layers()) do
            if layer.namespace == "rofi" then
              return
            end
          end
          if june_held then
            june_held = false
            return
          end
          hl.dispatch(hl.dsp.exec_cmd("june-desktop cycle"))
        end, { description = "June: live June on and off, or send what was said (Tab for her window)", non_consuming = true, ignore_mods = true })
        -- A click on another window takes the keyboard from live June: her layer holds it, and only Hyprland sees the click.
        -- The click goes on to the window as ever, and nothing runs unless she has the keyboard.
        for _, button in ipairs({ "mouse:272", "mouse:273", "mouse:274" }) do
          hl.bind(button, function()
            for _, layer in ipairs(hl.get_layers()) do
              if layer.namespace == "june-live" and layer.keyboard_interactivity == 1 then
                hl.dispatch(hl.dsp.exec_cmd("june-desktop elsewhere"))
                return
              end
            end
          end, { description = "June: the keyboard to the window clicked", non_consuming = true })
        end
        -- June opens task and file links in an Emacs frame named "June Emacs" (june-open in June's org/links). It floats
        -- over whatever is open, so a tiled layout never squeezes it and the frame being edited stays as it was. June's
        -- desktop client places it, over June's window or centred, with a rule of its own (june-emacs-place) set before
        -- the frame maps, and focuses it. It appears and moves at once: an animation would show it travelling.
        hl.window_rule({
          name = "june-emacs",
          match = { class = "^emacs$", title = "^June Emacs$" },
          float = true,
          no_anim = true,
        })
        -- Workshop Radio's picture in a window of its own is a picture-in-picture like any other (lua/rules/windows.lua).
        hl.window_rule({
          name = "pip-tag-june",
          match = { class = "^june-pip$" },
          tag = "+pip",
        })
      '';
  };
}
