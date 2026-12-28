# OmniRoute AI gateway (omega) — OpenAI-compatible router over free/cheap
# providers. nixpkgs 26.11 ships both the package and the service module
# (systemd, DATA_DIR=/var/lib/omniroute, dashboard + /v1 API on :20128).
# Bound on all interfaces and firewall-open, so REQUIRE_API_KEY=true gates
# /v1/* with keys issued in the dashboard instead of serving anonymous
# completions to the LAN.
{
  config,
  ...
}:
{
  services.omniroute = {
    enable = true;
    settings = {
      OMNIROUTE_SERVER_HOST = "0.0.0.0";
      REQUIRE_API_KEY = "true";
      # Browser writes through the Cloudflare tunnel arrive with the public
      # Origin; without an explicit base URL the origin check only accepts
      # loopback/RFC1918 direct access. Each of the three env names adds one
      # allowed origin candidate.
      OMNIROUTE_PUBLIC_BASE_URL = "https://llmgateway.tadeucruz.com";
      NEXT_PUBLIC_BASE_URL = "http://omega:20128";
      NEXT_PUBLIC_APP_URL = "http://192.168.0.2:20128";
    };
    # INITIAL_PASSWORD=... — headless bootstrap: the dashboard password is set
    # on first start, so the one-time [BOOTSTRAP] log token is never minted.
    environmentFiles = [ config.age.secrets.omniroute-password.path ];
  };

  networking.firewall.allowedTCPPorts = [ 20128 ];
}
