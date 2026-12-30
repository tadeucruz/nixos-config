# Resolves Cloudflare challenges for Prowlarr. LAN only — no openFirewall.
{
  ...
}:
{
  services.flaresolverr = {
    enable = true;
  };
}
