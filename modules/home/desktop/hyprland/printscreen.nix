{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.programs.printscreen;
  inherit (lib) mkOption types;
  inherit (config.networking) hostName;
  dir = with config.xdg.userDirs; rec {
    home = config.home.homeDirectory;
    screenshots = "${extraConfig.MEDIA or "${home}/media"}/screenshots";
    screencasts = "${extraConfig.MEDIA or "${home}/media"}/screencasts";
    icons = "${pkgs.papirus-icon-theme}/share/icons/Papirus-Dark/16x16/devices";
    cache = config.xdg.cacheHome;
  };

  barHeight = toString config.programs.waybar.settings.bar.height;

  printscreen = pkgs.self.mkScript {
    path = with pkgs; [
      ffmpeg
      gawk # awk
      grim # capture image
      hyprpicker # color picker
      libnotify # notify-send
      pngquant # optimize image
      procps # pidof kill
      pulseaudio # pactl
      unstable.satty # annotate image
      slurp # crop screen selection
      (tesseract.override {enableLanguages = ["eng"];}) # English screen text
      zbar # QR codes
      wf-recorder # capture video
      wl-clipboard # wl-copy
    ];
    name = "printscreen";
    text = let
      wf = {
        codec =
          if cfg.codec == ""
          then ""
          else "--codec ${cfg.codec}";
        framerate =
          if cfg.framerate > 0
          then "--framerate ${toString cfg.framerate}"
          else "";
        params = toString (lib.mapAttrsToList
          (n: v: "-p ${toString n}=${toString v}")
          cfg.params);
      };
    in
      # bash
      ''
        # Only the recorder started here counts, not any other wf-recorder
        pidfile="$XDG_RUNTIME_DIR/printscreen.pid"

        printscreen_color() {
          hyprpicker -al
          notify-send "$(wl-paste)"
        }

        printscreen_image() {
          # Save location
          local output
          output="${dir.screenshots}/${hostName}-$(date '+%Y%m%d-%H%M%S').png"
          mkdir -p $(dirname $output)

          # Focused display in hyprland
          local display
          display="-o $(hyprctl monitors | awk '/Monitor/{mon=$2} /focused: yes/{print mon}')"

          # Capture display, pipe to satty for cropping/annotations, pipe to pngquant for optimization
          # Keep the minimum quality at 0: above that, pngquant writes nothing for colourful images
          grim $display -t ppm -c - |
            satty --filename - \
                  --initial-tool=crop \
                  --actions-on-enter=save-to-file,exit \
                  --actions-on-escape=exit \
                  --output-filename - |
            pngquant --quality=0-80 --speed=1 --strip --output "$output" -

          # Also copy saved file to clipboard
          wl-copy --type image/png <"$output"

          # Notification when done
          notify-send 'Screenshot' "$output" -i "${dir.icons}/camera.svg"
        }

        # Stop capture, never start one
        printscreen_stop() {
          if [[ "$(printscreen_status)" == "video" ]]; then
            pkill --signal SIGINT --pidfile "$pidfile" wf-recorder || true
            # Only the first stop gets the file and waits for the encoder to finish
            mv ${dir.cache}/recorder ${dir.cache}/recorder.stopping 2>/dev/null || return 0
            notify-send 'Finishing recording…' -i "${dir.icons}/camera.svg"
            # Killing a busy encoder ruins the file, so only give up after 30s with nothing written
            local output size last="" since=$SECONDS title='Ended capture'
            output="$(<${dir.cache}/recorder.stopping)"
            while [[ "$(printscreen_status)" == "video" ]]; do
              size="$(stat -c %s "$output" 2>/dev/null || true)"
              if [[ "$size" != "$last" ]]; then
                last="$size"
                since=$SECONDS
              elif ((SECONDS - since >= 30)); then
                pkill --signal SIGKILL --pidfile "$pidfile" wf-recorder || true
                title='Recorder hung, file may be damaged'
              fi
              sleep 0.1
            done
            wl-copy<${dir.cache}/recorder.stopping
            rm -f ${dir.cache}/recorder.stopping
            notify-send "$title" "$output" -i "${dir.icons}/camera.svg"
          fi
          pkill -RTMIN+8 waybar # toggle indicator
        }

        printscreen_video() {

          # Toggle capture off (if recording)
          if [[ "$(printscreen_status)" == "video" ]]; then
            printscreen_stop

          # Toggle capture on
          else

            # Save location
            output="${dir.screencasts}/${hostName}-$(date '+%Y%m%d-%H%M%S').mp4"
            mkdir -p $(dirname $output)
            echo "$output">${dir.cache}/recorder

            # Record screen
            coords="$(slurp)"
            if [[ -n "$coords" ]]; then
              # wf-recorder takes one audio device, so mix system audio and mic in a temporary sink
              local source mix
              mix="$(pactl load-module module-null-sink sink_name=printscreen)"
              # Without a mic, the default source is already the system audio
              for source in $(printf '%s\n' "$(pactl get-default-sink).monitor" "$(pactl get-default-source)" | sort -u); do
                mix="$(pactl load-module module-loopback source="$source" sink=printscreen latency_msec=30) $mix"
              done
              {
                # Waiting for screen damage can block forever, leaving no video and a recorder that cannot stop
                wf-recorder --no-damage --geometry "$coords" ${wf.framerate} ${wf.codec} ${wf.params} --audio=printscreen.monitor -f "$output" &
                echo $! >"$pidfile"
                pkill -RTMIN+8 waybar || true # toggle indicator
                wait $! || true
                rm -f "$pidfile"
                pkill -RTMIN+8 waybar || true # toggle indicator
                for module in $mix; do pactl unload-module "$module"; done
              } &
            fi
          fi
        }

        printscreen_status() {
          if pgrep --pidfile "$pidfile" wf-recorder >/dev/null 2>&1; then
            echo "video"
          else
            echo ""
          fi
        }

        ${builtins.readFile ./capture-read.sh}

        case "''${1-}" in
          color | c)
            printscreen_color
            ;;
          image | i)
            printscreen_image
            ;;
          video | v)
            printscreen_video
            ;;
          stop)
            printscreen_stop
            ;;
          text | qr)
            printscreen_read "$1"
            ;;
          status | s)
            printscreen_status
            ;;
          help | *)
            echo "Usage: printscreen ACTION"
            echo
            echo "  color"
            echo "  image"
            echo "  video"
            echo "  stop (recording)"
            echo "  text (English OCR)"
            echo "  qr (private clipboard)"
            echo "  status"
            echo "  help"
            ;;
        esac
      '';
  };
in {
  options.programs.printscreen = {
    enable = mkOption {
      type = types.bool;
      default = true;
      example = false;
    };
    codec = mkOption {
      type = types.str;
      default = "";
      example = "libsvtav1";
    };
    params = mkOption {
      type = types.attrs;
      default = {};
      example = {
        preset = 5;
        crf = 45;
      };
    };
    framerate = mkOption {
      type = types.int;
      default = 0;
      example = 20;
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [printscreen];

    wayland.windowManager.hyprland.lua.features.printscreen =
      # lua
      ''
        util.exec("PRINT", "printscreen image")
        util.exec("ALT + PRINT", "printscreen video")
        util.exec("SHIFT + PRINT", "printscreen video")
        util.exec("CTRL + PRINT", "printscreen color")
        util.exec("SUPER + PRINT", "printscreen text", { description = "Read screen text" })
        util.exec("SUPER + SHIFT + PRINT", "printscreen qr", { description = "Read QR to private clipboard" })

        -- Fill the space below the bar as a plain float. Any fullscreen state here
        -- would knock the workspace's current fullscreen window out of its own.
        hl.window_rule({
          name = "satty-float",
          match = { class = "com.gabm.satty" },
          float = true,
          move = "0 ${barHeight}",
          size = "monitor_w monitor_h-${barHeight}",
          rounding = 0,
        })
      '';
    xdg.configFile."satty/config.toml" = let
      settings = {
        general = {
          early-exit = true;
          corner-roundness = 12;
          initial-tool = "crop";
          copy-command = "${pkgs.wl-clipboard}/bin/wl-copy";
          annotation-size-factor = 1;
          output-filename = "${dir.screenshots}/${hostName}-%Y%m%d-%H%M%S.png";
          save-after-copy = false;
          default-hide-toolbars = false;
          primary-highlighter = "block"; # block, freehand
          disable-notifications = false;
          actions-on-right-click = []; # save-to-clipboard, save-to-file, exit
          actions-on-enter = ["save-to-file" "exit"]; # save-to-clipboard, save-to-file, exit
          actions-on-escape = ["exit"]; # save-to-clipboard, save-to-file, exit
          no-window-decoration = true;
        };
        # keybinds = {
        #   pointer = "p"; crop = "c"; brush = "b"; line = "i"; arrow = "z"; rectangle = "r";
        #   ellipse = "e"; text = "t"; marker = "m"; blur = "u"; highlight = "g";
        # };
        font = {
          family = "Roboto";
          style = "Regular";
        };
        color-palette.palette = [
          "#dc143c"
          "#00ffff"
          "#a52a2a"
          "#ff1493"
          "#ffd700"
          "#008000"
        ];
      };
    in {
      source = (pkgs.formats.toml {}).generate "satty-config.toml" settings;
    };
  };
}
