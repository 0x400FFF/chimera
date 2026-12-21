{chimera, ...}: let
  mkExtension = short: {
    install_url = "https://addons.mozilla.org/firefox/downloads/latest/${short}/latest.xpi";
    installation_mode = "force_installed";
    updates_disabled = true;
  };

  # prefs every profile gets
  common = {
    # use the classic profiles.ini flow only. The toolbar profile button reads
    # a separate profile-group db that Home Manager can't populate, so it
    # would show a different list than about:profiles.
    "browser.profiles.enabled" = false;

    # --- moderate RAM limits ---
    # in-memory page cache cap, in KB
    "browser.cache.memory.capacity" = 262144;
    # keep a usable back/forward history and page-snapshot cache
    "browser.sessionhistory.max_entries" = 25;
    "browser.sessionhistory.max_total_viewers" = 4;
    # restore tab state without aggressively pruning undo/restore entries
    "browser.sessionstore.max_tabs_undo" = 10;
    "browser.sessionstore.max_concurrent_tabs" = 3;
    "browser.sessionstore.preload" = true;
    "browser.sessionstore.restore_on_demand" = true;
    # let GC run at the stock threshold, in MB of JS heap
    "javascript.options.mem.high_water_mark" = 128;
    # keep the default content-process count
    "dom.ipc.processCount" = 8;

    # --- tab unloading ---
    # built-in unloader: discards least-recently-used tabs (never media/PiP/
    # WebRTC, pinned deprioritized) when the memory-pressure detector fires
    "browser.tabs.unloadOnLowMemory" = true;
    # wait the stock 10 min of inactivity before unloading
    "browser.tabs.min_inactive_duration_before_unload" = 600000;
  };

  # full anti-fingerprinting: Main, Art, Pentest
  antiFingerprinting =
    common
    // {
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
  # FPP (lighter than RFP, pickable targets) spoofs only the screen-side
  # signals. RFP would win if both are on, so School must never get RFP.
  screenShield =
    common
    // {
      "privacy.fingerprintingProtection" = true;
      # -AllTargets first: keep FPP's default set OFF, enable only screen targets
      "privacy.fingerprintingProtection.overrides" = "-AllTargets,+ScreenRect,+ScreenAvailRect,+WindowScreenXY,+WindowInnerScreenXY,+WindowOuterSize,+ScreenPixelDepth,+CSSDeviceSize,+ScreenOrientation";
      "dom.disable_window_move_resize" = true;
      # auto-enable profile-installed extensions (Firenvim)
      "extensions.autoDisableScopes" = 0;
      # Firenvim connects to Neovim over ws://127.0.0.1; LNA blocks it on LibreWolf 154+
      "network.lna.websocket.enabled" = false;
    };

  # Pentest: secure, but must not get in the way of engagement work.
  # Overrides the stricter defaults above where they break testing flows.
  pentestPrefs =
    antiFingerprinting
    // {
      # cross-site flows (CSRF PoCs, SSO) need cookies that aren't partitioned
      "network.cookie.cookieBehavior" = 4;

      # apps check Referer; trimming it makes behaviour unrepresentative
      "network.http.referer.XOriginPolicy" = 0;
      "network.http.referer.XOriginTrimmingPolicy" = 0;
      "network.http.referer.trimmingPolicy" = 0;
      "network.http.sendRefererHeader" = 2;

      # plain-http targets + FoxyProxy interception must work
      "dom.security.https_only_mode" = false;
      "dom.security.https_only_mode_pbm" = false;

      # no GPU/WebGL fingerprint surface
      "webgl.disabled" = true;
      "dom.webgpu.enabled" = false;

      "privacy.trackingprotection.emailtracking.enabled" = true;
      "security.OCSP.enabled" = 1;
    };
in {
  # shared by every LibreWolf user. No profiles in here, so pentest can have its own.
  chimera.browser.librewolf.base = {
    homeManager = {
      config,
      lib,
      pkgs,
      ...
    }: let
      # native messaging host that launches the nvf-built Neovim for the browser extension
      firenvimHost = pkgs.runCommand "firenvim-native-host" {} ''
        mkdir -p $out/bin $out/lib/mozilla/native-messaging-hosts
        cat > $out/lib/mozilla/native-messaging-hosts/firenvim.json <<EOF
        {
          "name": "firenvim",
          "description": "Turn your browser into a Neovim GUI.",
          "path": "$out/bin/firenvim",
          "type": "stdio",
          "allowed_extensions": ["firenvim@lacamb.re"]
        }
        EOF
        cat > $out/bin/firenvim <<'FIRENVIM'
        #!${pkgs.runtimeShell}
        set -e
        runtime_dir="''${XDG_RUNTIME_DIR:-/tmp}/firenvim"
        mkdir -p "$runtime_dir"
        cd "$runtime_dir"
        unset NVIM_LISTEN_ADDRESS
        if [ -n "$VIM" ] && [ ! -d "$VIM" ]; then unset VIM; fi
        if [ -n "$VIMRUNTIME" ] && [ ! -d "$VIMRUNTIME" ]; then unset VIMRUNTIME; fi
        exec ${config.programs.nvf.finalPackage}/bin/nvim --headless \
          --cmd "let g:firenvim_config={'globalSettings':{},'localSettings':{'.*':{}}}|let g:firenvim_i=[]|let g:firenvim_o=[]|let g:Firenvim_oi={i,d,e->add(g:firenvim_i,d)}|let g:Firenvim_oo={t->[chansend(2,t)]+add(g:firenvim_o,t)}|let g:firenvim_c=stdioopen({'on_stdin':{i,d,e->g:Firenvim_oi(i,d,e)},'on_print':{t->g:Firenvim_oo(t)}})" \
          --cmd "let g:started_by_firenvim = v:true" \
          -c "call firenvim#run()"
        FIRENVIM
        chmod +x $out/bin/firenvim
      '';
    in {
      # Mod+B is owned here, not by binds.nix
      wayland.windowManager.niri.settings.binds = {
        "Mod+B" = {
          _props.hotkey-overlay-title = "Open Browser";
          spawn = "librewolf"; # opens the default profile
        };
      };

      # one Vicinae entry per profile that exists, generated from the profile
      # list. --no-remote lets profiles run side by side.
      xdg.desktopEntries =
        lib.mapAttrs' (name: _:
          lib.nameValuePair "librewolf-${lib.toLower name}" {
            name = "LibreWolf (${name})";
            genericName = "Web Browser";
            exec = "librewolf -P ${name} --no-remote %U";
            icon = "librewolf";
            terminal = false;
            categories = ["Network" "WebBrowser"];
          })
        config.programs.librewolf.profiles;

      programs.librewolf = {
        enable = true;
        # package defaults to pkgs.librewolf; not librewolf-bin

        # pin one profile root; HM writes profiles.ini + profiles here
        configPath = ".librewolf";

        nativeMessagingHosts = [firenvimHost];

        languagePacks = ["en-US"];

        policies = {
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

          # extensions: nothing but this list. Policies are install-wide, so
          # only extensions every profile should have are force-installed here.
          ExtensionSettings = {
            "*".installation_mode = "blocked";
            "uBlock0@raymondhill.net" = mkExtension "ublock-origin";
            "{73a6fe31-595d-460b-a920-fcc0f8843232}" = mkExtension "noscript";
            "vpn@proton.ch" = mkExtension "proton-vpn-firefox-extension";
            "78272b6fa58f4a1abaac99321d503a20@proton.me" = mkExtension "proton-pass";
            "{f1ec051a-61c9-4613-a6bc-17253b7b3bf3}" = mkExtension "teto";
            "addon@darkreader.org" = mkExtension "darkreader";
            "{a6c4a591-f1b2-4f03-b3ff-767e5bedf4e7}" = mkExtension "user-agent-string-switcher";
            # only installed in the School profile; allowed so the catch-all doesn't block it
            "firenvim@lacamb.re".installation_mode = "allowed";
          };
        };
      };
    };
  };

  # personal: Main, Art, School
  chimera.browser.librewolf = {
    includes = [chimera.browser.librewolf.base];

    homeManager = {pkgs, ...}: let
      # AMO XPI as a profile-installable package, keyed by its Gecko addon id
      firenvim =
        pkgs.runCommand "firenvim-xpi" {
          src = pkgs.fetchurl {
            url = "https://addons.mozilla.org/firefox/downloads/latest/firenvim/latest.xpi";
            hash = "sha256-8xVYg8mi0i7HPqi3RiSWktGX6b/2BWc9WdcN3CDB7Lc=";
          };
        } ''
          install -Dm644 "$src" "$out/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}/firenvim@lacamb.re.xpi"
        ''
        // {
          addonId = "firenvim@lacamb.re";
        };
    in {
      programs.librewolf = {
        policies.Cookies.Allow = [
          # Google (account + services)
          "https://accounts.google.com"
          "https://google.com"
          "https://www.google.com"
          "https://youtube.com"
          "https://www.youtube.com"
          "https://gmail.com"
          "https://mail.google.com"

          # Facebook / Meta
          "https://facebook.com"
          "https://www.facebook.com"
          "https://messenger.com"
          "https://www.messenger.com"
        ];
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
            extensions.packages = [firenvim];
          };
        };
      };
    };
  };
  # pentest-user (machina-mori): one profile, Wappalyzer + FoxyProxy.
  # Include ONLY this aspect for that user, or the personal profiles come back.
  chimera.browser.librewolf.pentest = {
    includes = [chimera.browser.librewolf.base];

    homeManager = {...}: {
      programs.librewolf = {
        policies.ExtensionSettings = {
          "wappalyzer@crunchlabz.com" = mkExtension "wappalyzer";
          "foxyproxy@eric.h.jung" = mkExtension "foxyproxy-standard";
        };

        profiles.Pentest = {
          id = 0;
          isDefault = true;
          settings = pentestPrefs;
        };
      };
    };
  };
}
