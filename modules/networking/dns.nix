{ ... }:
{
  services.resolved = {
    # Tailscale's resolvconf hijack captured an empty upstream list after wake
    # (SERVFAIL). resolved integrates via D-Bus instead of overwriting resolv.conf.
    enable = true;
    # Avahi is the sole mDNS responder: resolved's mDNS fights over the
    # hostname (avahi climbed to omega-114.local, breaking SMB discovery).
    settings.Resolve.MulticastDNS = "no";
  };
}
