{
  chimera.networking = {
    nixos = {
      pkgs,
      lib,
      ...
    }: {
      networking = {
        networkmanager = {
          enable = true;
          wifi.powersave = false;
        };
        nftables.enable = true;
        wireguard.enable = true;
        firewall.trustedInterfaces = ["virbr0" "podman0" "docker0"];
        resolvconf.extraOptions = ["timeout:1" "attempts:2"];
      };

      services.dnsmasq = {
        enable = true;
        resolveLocalQueries = true;
        settings = {
          listen-address = "127.0.0.1";
          bind-interfaces = true;
          cache-size = 10000;
          dns-forward-max = 1000;

          # ignore resolvconf's DHCP-derived upstreams
          no-resolv = lib.mkForce true;
          # the default upstream lives here, so it can be switched at runtime
          servers-file = "/run/dnsmasq-servers.conf";
          # use router over firewall IP. otherwise shit breaks
          server = [
            "/chimera.moe/192.168.1.1"
          ];
        };
      };

      # every (re)start defaults to Cloudflare
      systemd.services.dnsmasq.preStart = ''
        printf 'server=1.1.1.1\nserver=1.0.0.1\n' > /run/dnsmasq-servers.conf
        chmod 0644 /run/dnsmasq-servers.conf
      '';

      environment.systemPackages = [
        (pkgs.writeShellScriptBin "dns-mode" ''
          set -eu
          f=/run/dnsmasq-servers.conf
          case "''${1:-}" in
            cf|cloudflare)
              printf 'server=1.1.1.1\nserver=1.0.0.1\n' | sudo tee $f >/dev/null ;;
            router|dhcp)
              # the router(s) DHCP handed out on the current network
              grep '^nameserver' /etc/dnsmasq-resolv.conf \
                | awk '{print "server=" $2}' | sudo tee $f >/dev/null ;;
            *) echo "usage: dns-mode cf|router"; cat $f; exit 1 ;;
          esac
          sudo systemctl reload dnsmasq || sudo pkill -HUP dnsmasq
          cat $f
        '')
      ];
    };
  };
}
