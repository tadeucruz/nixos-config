{ lib, ... }:

{
  # RFC 7217 stable-privacy addresses: deterministic per network, no MAC leak.
  boot.kernel.sysctl = {
    "net.ipv6.conf.all.addr_gen_mode" = 3;
    "net.ipv6.conf.default.addr_gen_mode" = 3;
  };

  # Per-interface too: NetworkManager picks it up at creation.
  systemd.tmpfiles.rules = [
    "w /proc/sys/net/ipv6/conf/all/addr_gen_mode - - - - 3"
    "w /proc/sys/net/ipv6/conf/default/addr_gen_mode - - - - 3"
  ];
}
