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
      # Models whose template does not document `reasoning_effort` get `null` and
      # fall back to the server default.
      effort ? [
        "medium"
        "low"
        "xhigh"
      ],
    }:
    {
      inherit name;
      capabilities = {
        tools = true;
        reasoning =
          if effort == null then
            { supported = true; }
          else
            {
              supported = true;
              inherit effort;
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
          models."DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF:MTP-IQ4_XS" =
            localModel {
              name = "Qwen3.5-9B Defiant Fable MTP-IQ4_XS";
              context = 16384;
              output = 4096;
              effort = null;
            };
          models."ornith-ai/Ornith-1.5-9B-GGUF:Q8_0" = localModel {
            name = "Ornith-1.5-9B Q8_0";
            context = 32768;
            output = 8192;
            effort = null;
          };
          models."unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS" = localModel {
            name = "Qwen4-35B-A3B UD-IQ2_XS";
            context = 32768;
            output = 8192;
            effort = null;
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
          models."DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF:MTP-Q5_K_M" =
            localModel {
              name = "Qwen3.5-9B Defiant Fable MTP-Q5_K_M";
              context = 32768;
              output = 8192;
              effort = null;
            };
          models."ornith-ai/Ornith-1.5-35B-A3B-GGUF:Q4_K_M" = localModel {
            name = "Ornith-1.5-35B-A3B Q4_K_M";
            context = 1048576;
            output = 32768;
            effort = null;
          };
          models."unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS" = localModel {
            name = "Qwen4-35B-A3B UD-IQ3_XXS";
            context = 32768;
            output = 8192;
            effort = null;
          };
        };
        qwen-prothean = mkLocal {
          name = "Prothean";
          baseURL = "http://prothean:9931/v1";
          models."unsloth/Qwen3.8-27B-GGUF:UD-Q2_K_XL" = localModel {
            name = "Qwen3.8-27B UD-Q2_K_XL";
            context = 8192;
            output = 2048;
          };
          models."DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF:MTP-IQ3_M" =
            localModel {
              name = "Qwen3.5-9B Defiant Fable MTP-IQ3_M";
              # Alinhado com o `local-ai` prothean (ctx=12288). Antes 8192 — número
              # artificialmente baixo; o servidor serve 12288, então o opencode
              # estava cortando ~50% de contexto de graça.
              context = 12288;
              output = 2048;
              effort = null;
            };
          models."ornith-ai/Ornith-1.5-9B-GGUF:Q4_K_M" = localModel {
            name = "Ornith-1.5-9B Q4_K_M";
            context = 4096;
            output = 1024;
            effort = null;
          };
          models."unsloth/Qwen4-35B-A3B-GGUF:UD-IQ1_S" = localModel {
            name = "Qwen4-35B-A3B UD-IQ1_S";
            context = 8192;
            output = 2048;
            effort = null;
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

  # OpenCode 2 rewrites these files from the TUI. Force the Nix version on every
  # activation so accidental in-app changes are discarded on the next switch.
  xdg.configFile = {
    "opencode/opencode.json".force = true;
    "opencode/cli.json".force = true;
  };
}
