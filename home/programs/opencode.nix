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
        reasoning.supported = true;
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
        ornith = mkLocal {
          name = "Normandy";
          baseURL = "http://localhost:9931/v1";
          models = {
            "ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M" = localModel {
              name = "Ornith-1.5-9B Q4_K_M";
              context = 65536;
              output = 32768;
            };
            "ornith-ai/Ornith-1.5-9B-GGUF:Q8_0" = localModel {
              name = "Ornith-1.5-9B Q8_0";
              context = 32768;
              output = 16384;
            };
          };
        };
        ornith-citadel = mkLocal {
          name = "Citadel";
          baseURL = "http://citadel:9931/v1";
          models."ornith-ai/Ornith-1.5-9B-GGUF:Q8_0" = localModel {
            name = "Ornith-1.5-9B Q8_0";
            context = 131072;
            output = 32768;
          };
        };
        ornith-prothean = mkLocal {
          name = "Prothean";
          baseURL = "http://prothean:9931/v1";
          models."ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M" = localModel {
            name = "Ornith-1.5-9B Q4_K_M";
            context = 65536;
            output = 32768;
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
