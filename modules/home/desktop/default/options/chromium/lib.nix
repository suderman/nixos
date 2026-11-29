{
  config,
  osConfig,
  lib,
  ...
}: let
  cfg = config.programs.chromium;

  # Add these switches to the wrapper or config
  switches = let
    # Convert extension names to comma-separated directories
    unpackedExtensionsDirs = lib.concatStringsSep "," (
      (map
        (name: "${osConfig.programs.chromium.dataDir}/${name}/extension")
        (builtins.attrNames cfg.unpackedExtensions))
      ++ ["${./copy-message-id}"]
    );

    # Enable these features in chromium
    features = lib.concatStringsSep "," [
      "DevToolsPrivacyUI"
      "EnableFingerprintingProtectionFilter:activation_level/enabled/enable_console_logging/true"
      "EnableFingerprintingProtectionFilterInIncognito:activation_level/enabled/enable_console_logging/true"
      "ImprovedSettingsUIOnDesktop"
      "MultiTabOrganization"
      "OneTimePermission"
      "TabOrganization"
      "TabOrganizationSettingsVisibility"
      "TabReorganization"
      "TabReorganizationDivider"
      "TabSearchPositionSetting"
      "TabstripDeclutter"
      "TabstripDedupe"
      "TaskManagerDesktopRefresh"
      "UseOzonePlatform"
      "WaylandLinuxDrmSyncobj" #wayland-linux-drm-syncobj (min kernel v6.11)
      "WaylandPerSurfaceScale" #wayland-per-window-scaling
      "WaylandTextInputV3" #wayland-text-input-v3
      "WaylandUiScale" #wayland-ui-scaling
      "WebRTCPipeWireCapturer"
      "WebUIDarkMode"
    ];
    # Used in webapps and browser
  in [
    "--user-data-dir=${cfg.dataDir}"
    "--disk-cache-dir=${cfg.runDir}"
    "--profile-directory=Default"
    "--disable-features=EnableTabMuting"
    "--disable-top-sites" # (relates to the browser's new tab page)
    "--enable-accelerated-video-decode"
    "--enable-features=${features}"
    "--enable-gpu-rasterization"
    "--enable-incognito-themes" # (browser's incognito mode)
    "--extension-mime-request-handling=always-prompt-for-install" # (browser extension handling)
    # Fingerprint noise is off since 2026-11-29. Randomizing canvas, text
    # metrics and client rects made bot and fraud checks block this browser
    # and chromium-agent (Best Western, PayPal); Firefox on the same IP was
    # fine. The noise itself marks the browser as unusual. Uncomment to trade
    # that breakage for resistance to cross-session fingerprint linking.
    # "--fingerprinting-canvas-image-data-noise" # (browser-specific privacy feature)
    # "--fingerprinting-canvas-measuretext-noise" # (browser-specific privacy feature)
    # "--fingerprinting-client-rects-noise" # (browser-specific privacy feature)
    "--load-extension=${unpackedExtensionsDirs}" # (browser extension loading)
    "--no-default-browser-check"
    "--ozone-platform=wayland"
    "--remove-referrers" # (browser privacy feature)
    "--password-store=basic" # persist website sessions
  ];

  # Create window class name from URL used by Chromium Web Apps
  # without keydify: https://example.com --> chrome-example.com__-Default
  #    with keydify: https://example.com --> chrome-example-com-default
  mkClass = arg: let
    inherit (builtins) isString;
    inherit (lib) hasPrefix removePrefix removeSuffix replaceStrings;
    toKeydClass = config.lib.keyd.mkClass;
    toClass = {
      url,
      profile ? null,
      keydify ? false,
    }: let
      removeProtocols = url: removePrefix "file://" (removePrefix "http://" (removePrefix "https://" url));
      removeSlashes = url: replaceStrings ["/"] ["_"] (removeSuffix "/" url);
      suffix =
        if isString profile
        then "-Profile.${profile}"
        else "-Default";
      class =
        if hasPrefix "file://" url
        then "chrome-_${removeSlashes (removeProtocols url)}${suffix}"
        else "chrome-${removeSlashes (removeProtocols url)}__${suffix}";
    in
      if keydify == true
      then (toKeydClass class)
      else class;
  in
    if isString arg
    then
      toClass {
        url = arg;
        keydify = true;
      }
    else toClass arg;

  # Create web app as desktop entry
  # config.xdg.desktopEntries = mkWebApp { name = "Example"; url = "https://example.com/"; };
  mkWebApp = {
    name,
    url,
    icon ? "internet-web-browser",
    profile ? null,
    class ? (mkClass {
      inherit url profile;
      keydify = false;
    }), # chrome-example.com__-Default
  }: let
    dir =
      if isNull profile
      then "Default"
      else "Profile.${profile}";
  in {
    "${class}" = {
      inherit name icon;
      exec =
        "${lib.getExe cfg.package} "
        + toString (switches
          ++ [
            ''--profile-directory=${dir}''
            ''--class="${class}"''
            ''--app="${url}"''
            "%U"
          ]);
    };
  };
in {
  lib.chromium = {
    inherit mkClass mkWebApp switches;
  };
}
