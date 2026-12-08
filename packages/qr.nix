# Wrapper script for zbarcam to convert QR codes into 32-byte hex
{
  pkgs,
  perSystem,
  ...
}:
perSystem.self.mkScript {
  path = [
    pkgs.v4l-utils
    pkgs.zbar
    perSystem.self.derive
  ];

  name = "qr";

  text =
    # bash
    ''
      # QR_FOCUS: fixed focus, 0 (far) to 250 (closest), or "auto" to keep
      # the camera's autofocus. QR_TIMEOUT: seconds to wait for a code.
      want_focus="''${QR_FOCUS:-200}"
      wait="''${QR_TIMEOUT:-120}"

      # Disable webcam autofocus and fix the focus, unless asked not to
      autofocus="" focus=""
      if [[ $want_focus != auto ]]; then
        autofocus="$(v4l2-ctl --get-ctrl=focus_automatic_continuous 2>/dev/null | cut -d' ' -f2 || echo "")"
        [[ -z "$autofocus" ]] || v4l2-ctl --set-ctrl=focus_automatic_continuous=0
        focus="$(v4l2-ctl --get-ctrl=focus_absolute 2>/dev/null | cut -d' ' -f2 || echo "")"
        [[ -z "$focus" ]] || v4l2-ctl --set-ctrl=focus_absolute="$want_focus"
      fi

      # Scan QR code from webcam
      qr="$(timeout "''${wait}s" zbarcam --oneshot --raw --set "*.enable=0" --set "qrcode.enable=1" && echo "")"

      # Reset webcam settings to what they were before
      [[ -z "$focus" ]] || v4l2-ctl --set-ctrl=focus_absolute=$focus
      [[ -z "$autofocus" ]] || v4l2-ctl --set-ctrl=focus_automatic_continuous=$autofocus

      # Output QR code as 32-byte hex
      [[ -z "$qr" ]] || derive hex <<<"$qr"
    '';
}
