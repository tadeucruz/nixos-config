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
      # Browser writes from a hostname (http://omega:20128) fail the origin
      # check: only RFC1918 IPs and loopback pass as direct-local-host.
      # Upstream reads all three env names as allowed origin candidates.
      OMNIROUTE_PUBLIC_BASE_URL = "http://omega:20128";
      NEXT_PUBLIC_BASE_URL = "http://192.168.0.2:20128";
    };
    # INITIAL_PASSWORD=... — headless bootstrap: the dashboard password is set
    # on first start, so the one-time [BOOTSTRAP] log token is never minted.
    environmentFiles = [ config.age.secrets.omniroute-password.path ];
  };

  networking.firewall.allowedTCPPorts = [ 20128 ];
}
