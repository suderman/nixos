{
  config,
  lib,
  pkgs,
  flake,
  ...
}: let
  cfg = config.programs.rofi;
in {
  imports = flake.lib.ls ./.;

  options.programs.rofi = {
    args = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    rasiConfig = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
    };
    rasiConfigPath = lib.mkOption {
      type = lib.types.str;
      default = "${builtins.dirOf cfg.configPath}/extra.rasi";
    };
    mode = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        slot1 = "combi";
      };
    };
  };

  config = {
    programs.rofi = {
      enable = true;
      package = pkgs.unstable.rofi;
      settings = {
        cycle = false;
        terminal = lib.getExe pkgs.kitty;
        modes = lib.mapAttrsToList (_: mode: mode) cfg.mode; # ordered modes
        show-icons = true;
        separator-style = "dash";
        sidebar-mode = true;
        scroll-method = 0;
        color-enabled = true;
        kb-accept-entry = ["space" "Return"];
        # keyd f13 arrives in Rofi as XKB code 191.
        kb-mode-next = ["[191]" "Shift+Right" "Control+Tab"];
        kb-mode-previous = ["Shift+[191]" "Shift+Left" "Control+ISO_Left_Tab"];
        me-select-entry = "MousePrimary";
        me-accept-entry = "!MousePrimary";
        kb-accept-custom = ["backslash" "Control+Return"];
      };
    };

    wayland.windowManager.hyprland.lua.features.rofi =
      # lua
      ''
        hl.layer_rule({
          name = "rofi-fade",
          match = { namespace = "^rofi$" },
          animation = "fade",
          dim_around = true,
        })
      '';

    home.file = {
      # Import extra rasi config at end of file
      "${cfg.configPath}".text = lib.mkAfter ''
        @import "extra"
      '';

      # Create extra config file next to default config
      "${cfg.rasiConfigPath}".text = ''
        configuration {
          ${builtins.concatStringsSep "\n" cfg.rasiConfig}
        }
      '';
    };

    # Use a real file for the rofi config to ease real-time tinkering
    home.localStorePath = [
      ".config/rofi/config.rasi"
      ".config/rofi/extra.rasi"
    ];

    # Special keyd keymaps for rofi
    services.keyd.layers = {
      rofi = {
        "super.tab" = "down";
        "super.grave" = "up";
        "super.j" = "down";
        "super.k" = "up";
        "super.h" = "left";
        "super.l" = "right";
        "super.enter" = "enter";
        "super.escape" = "escape";
        "super.q" = "escape";
        "super.x" = "escape";
      };
    };
  };
}
