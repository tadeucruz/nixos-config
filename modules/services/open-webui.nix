# Open-WebUI (omega) — chat frontend backed by three OpenAI-compatible
# endpoints: OpenRouter (cloud) plus the on-demand llama.cpp servers on
# citadel:9931 and prothean:9931 (started with `local-ai`). The OpenRouter key
# lives in agenix (`openrouter-token`) and reaches the service through a systemd
# credential, so it never lands in the Nix store or a world-readable unit file.
#
# ENABLE_PERSISTENT_CONFIG=False keeps the env below authoritative: otherwise
# Open-WebUI seeds these values into webui.db on first boot and later ignores
# the module (it stores/edits connections in the Admin UI). The trade-off is
# that config changes made in the UI reset on restart — edit this file instead.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.open-webui;

  start = pkgs.writeShellScript "open-webui-start" ''
    export OPENAI_API_KEYS="$(cat "$CREDENTIALS_DIRECTORY/openrouter");EMPTY;EMPTY"
    exec ${lib.getExe cfg.package} serve --host ${lib.escapeShellArg cfg.host} --port ${toString cfg.port}
  '';
in
{
  services.open-webui = {
    enable = true;
    host = "0.0.0.0";
    port = 3000;
    openFirewall = true;

    environment = {
      ENABLE_PERSISTENT_CONFIG = "False";
      OPENAI_API_BASE_URLS = "https://openrouter.ai/api/v1;http://citadel:9931/v1;http://prothean:9931/v1";
    };
  };

  systemd.services.open-webui.serviceConfig = {
    LoadCredential = "openrouter:${config.age.secrets.openrouter-token.path}";
    ExecStart = lib.mkForce start;
  };
}
