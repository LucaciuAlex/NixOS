{ config, lib, ... }:
let
  tailnet = "ribbon-cirius.ts.net";
  # true on the machine that runs your AdGuard config
  isDnsServer = config.services.adguardhome.enable;
in
{
  config = lib.mkMerge [
    {
      services.tailscale = {
        enable = true;
        # Applied declaratively through `tailscale set`
        extraSetFlags = [
          "--accept-dns=${lib.boolToString (!isDnsServer)}"
        ];
      };
    }

    # Clients: systemd-resolved sends tailnet names to Tailscale
    (lib.mkIf (!isDnsServer) {
      services.resolved.enable = true;
    })

    # DNS server: system -> AdGuard -> Tailscale (tailnet) or Unbound (the rest)
    (lib.mkIf isDnsServer {
      networking = {
        nameservers = [ "127.0.0.1" ];
        search = [ tailnet ];
        # Stop DHCP from replacing the nameserver
        networkmanager.dns = "none";
        dhcpcd.extraConfig = "nohook resolv.conf";
      };

      # Appended to the upstream_dns list in your DNS module
      services.adguardhome.settings.dns.upstream_dns = [
        "[/${tailnet}/]100.100.100.100"
      ];
    })
  ];
}
