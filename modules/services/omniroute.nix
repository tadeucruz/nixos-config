# OmniRoute AI gateway (omega): OpenAI-compatible router, :20128. REQUIRE_API_KEY gates /v1/*.
{
  services.omniroute = {
    enable = true;
    settings = {
      OMNIROUTE_SERVER_HOST = "0.0.0.0";
      REQUIRE_API_KEY = "true";
      # Tunnel writes carry the public Origin; the check needs the base URL.
      OMNIROUTE_PUBLIC_BASE_URL = "https://llmgateway.tadeucruz.com";
      PRICING_SYNC_ENABLED = "true";
      PRICING_SYNC_INTERVAL = "86400";
      MODELS_CATALOG_PREFIX_MODE = "alias";
    };
  };

  networking.firewall.allowedTCPPorts = [ 20128 ];
}
