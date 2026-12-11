# Managed via pi.nix's Home Manager module. settings.json and mcp.json are
# merged into the agent dir at launch (jq), not symlinked, so pi can still write
# auth.json, sessions/ and its own keys in those files.
#
# models.json is symlinked by hand instead of via the module's `models` option:
# that option only installs a copy when the file is missing (and removes a
# symlink first), so edits to the repo never reach ~/.pi/agent/models.json.
{ inputs, ... }:
{
  imports = [ inputs.pi.homeModules.default ];

  programs.pi.coding-agent = {
    enable = true;

    rules = ../ai/AGENTS.md;

    settings = {
      defaultProvider = "openrouter";
      defaultModel = "openrouter/auto";
      defaultThinkingLevel = "medium";

      # Sent to llama.cpp as `thinking_budget_tokens`, which overrides the
      # server's `--reasoning-budget`. Caps CoT per level so the thinking
      # level picked in pi actually changes how long the model reasons.
      thinkingBudgets = {
        minimal = 512;
        low = 1024;
        medium = 2048;
        high = 4096;
      };

      # Pinned for reproducibility; bump like flake inputs.
      packages = [
        "npm:@bacnh85/pi-ponytail@0.1.18"
        "npm:@juicesharp/rpiv-ask-user-question@2.16.0"
        "npm:@juicesharp/rpiv-todo@2.16.0"
        "npm:@narumitw/pi-plan-mode@0.64.0"
        "npm:billion-context@0.1.219"
        "npm:pi-caveman@1.0.12"
        "npm:pi-web-access@0.48.0"
      ];
    };

    environment.OPENROUTER_API_KEY.file = "/run/agenix/openrouter-token";
  };

  # pi never writes models.json, so a store symlink keeps it in sync on every
  # rebuild. The module's `models` option would only seed a copy once.
  home.file.".pi/agent/models.json" = {
    source = ./pi/models.json;
    force = true;
  };
}
