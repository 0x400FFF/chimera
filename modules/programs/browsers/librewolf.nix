{chimera, ...}: let
  # full anti-fingerprinting + hardening; applied to every profile in `base`
  antiFingerprinting = {
    # resistFingerprinting (RFP): spoof screen size to window size, zero window
    # origin, sanitize WebGL/canvas/fonts, UTC time, fixed timer precision,
    # uniform UA... one all-or-nothing switch
    "privacy.resistFingerprinting" = true;
    # pad content to common-size buckets so exact window size isn't observable
    "privacy.resistFingerprinting.letterboxing" = true;

    # tracking protection + total cookie protection
    "privacy.trackingprotection.enabled" = true;
    "privacy.trackingprotection.fingerprinting.enabled" = true;
    "privacy.trackingprotection.cryptomining.enabled" = true;
    "privacy.trackingprotection.socialtracking.enabled" = true;
    "network.cookie.cookieBehavior" = 5;

    # referer minimization
    "network.http.referer.XOriginPolicy" = 2;
    "network.http.referer.XOriginTrimmingPolicy" = 2;
    "network.http.referer.trimmingPolicy" = 2;
    "network.http.sendRefererHeader" = 1;

    # no speculative connections / prefetching
    "network.dns.disablePrefetch" = true;
    "network.prefetch-next" = false;
    "network.predictor.enabled" = false;
    "network.predictor.enable-prefetch" = false;
    "browser.send_pings" = false;
    "browser.urlbar.speculativeConnect.enabled" = false;

    # no WebRTC (IP leak), no motion/position sensors
    "media.peerconnection.enabled" = false;
    "dom.battery.enabled" = false;

    # block JS window placement (probing a second monitor)
    "dom.disable_window_move_resize" = true;
  };

  # School: hide a second monitor WITHOUT full RFP breakage.
  # Firefox can't report `screen.isExtended`/`getScreenDetails`, and with FPP
  # (lighter than RFP, pickable targets) we spoof only the screen-side signals:
  # total screen rect, available rect, window origin, outer size, pixel depth,
  # CSS device size. RFP would win if both are on, so School uses FPP alone.
  screenShield = {
    "privacy.fingerprintingProtection" = true;
    "privacy.fingerprintingProtection.overrides" =
      "+ScreenRect,+ScreenAvailRect,+WindowScreenXY,+WindowInnerScreenXY,+WindowOuterSize,+ScreenPixelDepth,+CSSDeviceSize,+ScreenOrientation";
    "dom.disable_window_move_resize" = true;
  };

  # pentest-user: max anti-fingerprinting + security on top of base.
  # NOT `dom.security.https_only_mode` / mixed-content upgrades: pentesting
  # plain-http targets + FoxyProxy interception would break.
  maxHardening = antiFingerprinting
    // {
      # no GPU/WebGL/WebGPU fingerprint surface
      "webgl.disabled" = true;
      "dom.webgpu.enabled" = false;

      # no clipboard spying, no PDF JS attack surface
      "dom.event.clipboardevents.enabled" = false;
      "pdfjs.disabled" = true;

      "privacy.trackingprotection.emailtracking.enabled" = true;

      # stricter TLS
      "security.tls.version.min" = 3;
      "security.OCSP.enabled" = 1;

      # keep nothing between sessions
      "privacy.sanitize.sanitizeOnShutdown" = true;
      "privacy.clearOnShutdown.cache" = true;
      "privacy.clearOnShutdown.cookies" = true;
      "privacy.clearOnShutdown.sessions" = true;
      "privacy.clearOnShutdown.offlineApps" = true;
    };
in {
  chimera.browser.librewolf.base = {
    homeManager = {...}: {
      # Mod+B is owned here, not by binds.nix
      wayland.windowManager.niri.settings.binds = {
        "Mod+B" = {
          _props.hotkey-overlay-title = "Open Browser";
          spawn = "librewolf";
        };
      };

      programs.librewolf = {
        enable = true;
        # package defaults to pkgs.librewolf; not librewolf-bin

        languagePacks = ["en-US"];

        policies = let
          mkExtension = short: {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/${short}/latest.xpi";
            installation_mode = "force_installed";
            updates_disabled = true;
          };
        in {
          # updates / background
          AppAutoUpdate = false;
          BackgroundAppUpdate = false;
          ExtensionUpdate = false;

          # no telemetry / studies / sync / pocket / screenshots
          DisableTelemetry = true;
          DisableFirefoxStudies = true;
          DisableFirefoxAccounts = true;
          DisableFirefoxScreenshots = true;
          DisablePocket = true;
          DisableSetDesktopBackground = true;
          DisableProfileImport = true;
          DisableProfileRefresh = true;

          # don't nag about being default browser
          DontCheckDefaultBrowser = true;

          # no password capture; pair with an external manager
          OfferToSaveLogins = false;
          PasswordManagerEnabled = false;
          DisableFormHistory = true;
          DisablePasswordReveal = true;
          DisableMasterPasswordCreation = true;

          # keep inspectable
          BlockAboutConfig = false;
          BlockAboutProfiles = false;
          BlockAboutSupport = false;

          # extensions: nothing but this list
          ExtensionSettings = {
            "*".installation_mode = "blocked";
            "uBlock0@raymondhill.net" = mkExtension "ublock-origin";
            "{73a6fe31-595d-460b-a920-fcc0f8843232}" = mkExtension "noscript";
            "vpn@proton.ch" = mkExtension "proton-vpn-firefox-extension";
            "78272b6fa58f4a1abaac99321d503a20@proton.me" = mkExtension "proton-pass";
          };
        };

        profiles = {
          Main = {
            id = 0;
            isDefault = true;
            settings = antiFingerprinting;
            search = {
              force = true;
              default = "ddg";
              privateDefault = "ddg";
            };
          };

          Art = {
            id = 1;
            settings = antiFingerprinting;
          };

          # second-monitor shielding (see screenShield)
          School = {
            id = 2;
            settings = screenShield;
          };
        };
      };
    };
  };

  chimera.browser.librewolf = {
    includes = [chimera.browser.librewolf.base];
  };

  # pentest-user (machina-mori): max anti-fingerprinting + security.
  # appends Wappalyzer + FoxyProxy like the old helium-pentest.
  chimera.browser.librewolf.pentest = {
    includes = [chimera.browser.librewolf.base];

    homeManager = {...}: let
      mkExtension = short: {
        install_url = "https://addons.mozilla.org/firefox/downloads/latest/${short}/latest.xpi";
        installation_mode = "force_installed";
        updates_disabled = true;
      };
    in {
      programs.librewolf = {
        policies.ExtensionSettings = {
          "wappalyzer@crunchlabz.com" = mkExtension "wappalyzer";
          "foxyproxy@eric.h.jung" = mkExtension "foxyproxy-standard";
        };

        profiles = {
          Main.settings = maxHardening;
          Art.settings = maxHardening;
          School.settings = maxHardening;
        };
      };
    };
  };
}
