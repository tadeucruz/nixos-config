{
  inputs,
  pkgs,
  ...
}:
let
  # Same opencode version on every host, including those tracking nixpkgs-stable.
  opencode = inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.opencode;

  mkLocal =
    {
      name,
      baseURL,
      models,
    }:
    {
      inherit name;
      package = "@opencode/ai/providers/openai-compatible";
      settings = {
        inherit baseURL;
        apiKey = "EMPTY";
      };
      inherit models;
    };

  localModel =
    {
      name,
      context,
      output,
    }:
    {
      inherit name;
      capabilities = {
        tools = true;
        reasoning = {
          supported = true;
          effort = [
            "medium"
            "low"
            "xhigh"
          ];
        };
      };
      compatibility.reasoningField = "reasoning_content";
      limit = { inherit context output; };
    };
in
{
  programs.opencode = {
    enable = true;
    package = opencode;
    # Global instructions, loaded in every session (shared with pi).
    context = ../ai/AGENTS.md;

    # Model IDs must match llama-server's `--alias` (see llama-server.md), otherwise
    # opencode asks for a model the server does not advertise.
    settings = {
      model = "openrouter/openrouter/auto";
      update = "disable"; # the binary is managed by Nix
      providers = {
        # Key is read from the agenix file at runtime; {file:...} keeps it out of
        # the store. A key saved through /connect (opencode.db) wins over this.
        openrouter.settings.apiKey = "{file:/run/agenix/openrouter-token}";
        qwen-normandy = mkLocal {
          name = "Normandy";
          baseURL = "http://localhost:9931/v1";
          models."unsloth/Qwen3.8-27B-GGUF:UD-Q3_K_XL" = localModel {
            name = "Qwen3.8-27B UD-Q3_K_XL";
            context = 32768;
            output = 8192;
          };
        };
        qwen-citadel = mkLocal {
          name = "Citadel";
          baseURL = "http://citadel:9931/v1";
          models."unsloth/Qwen3.8-27B-GGUF:UD-Q4_K_XL" = localModel {
            name = "Qwen3.8-27B UD-Q4_K_XL";
            context = 65536;
            output = 16384;
          };
        };
        qwen-prothean = mkLocal {
          name = "Prothean";
          baseURL = "http://prothean:9931/v1";
          models."unsloth/Qwen3.8-27B-GGUF:UD-Q2_K_XL" = localModel {
            name = "Qwen3.8-27B UD-Q2_K_XL";
            context = 16384;
            output = 4096;
          };
        };
      };
    };

    # The TUI must not write these: changes go through Nix and a rebuild.
    cli = {
      diffs.wrap = "word";
      session = {
        sidebar = "hide";
        scrollbar = false;
        thinking = "hide";
      };
      animations = true;
    };

    validateFiles = {
      config = true;
      cli = true;
    };
  };
}
