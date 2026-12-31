# llama.cpp router-mode preset (--models-preset), one section per model.
# Section name == model id seen by clients, so ids are "<model>-<hostname>"
# to keep OmniRoute entries unique per machine.
{ hostname }:
let
  inherit (builtins)
    attrNames
    concatStringsSep
    isBool
    map
    toString
    ;

  # Options shared by every model. Router CLI args still win over these.
  global = {
    mmproj-auto = false; # nixpkgs mtmd lacks the muse-glimmer projector (PR #35153)
    flash-attn = "on";
    load-mode = "mmap";
    parallel = 1;
    jinja = true;
    # Unload the model (RAM + KV) after an hour without requests.
    sleep-idle-seconds = 3600;
    # The router always scans the HF cache and lists every GGUF it finds as a
    # [cache] entry; this hides the ones already served by a preset, so
    # /models only shows what this file configures.
    dedup-cache-models = true;
  };

  qwenSampling = {
    temp = 1.0;
    top-p = 0.95;
    top-k = 20;
    min-p = 0.0;
    presence-penalty = 0.0;
    repeat-penalty = 1.0;
  };

  hosts = {
    citadel = {
      default = "meta-muse-glimmer";
      models = {
        # Qwen4-35B-A3B UD3.5 UD-IQ3_XXS (28.7 GB download, 17.2 GB resident:
        # engram IQ4_NL 11.5 GB lazy on SSD via mmap + -ot PLE=CPU). Measured
        # (llama.cpp 1.2.0): prefill ~1480 t/s, decode ~56 t/s @512k ctx. q4_0 K
        # shrinks KV 512k 4.06 -> 2.81 GB, so only --n-cpu-moe 10 (~3.6 GB
        # experts) stays on RAM. No --spec-type draft-mtp: MTP draft context +
        # cuBLAS workspace OOM at 20 GB here. To retry MTP, drop ctx-size to
        # 262144 first.
        qwen4 = {
          hf = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS";
          n-gpu-layers = 99;
          ctx-size = 524288;
          cache-type-k = "q4_0";
          cache-type-v = "q4_0";
          n-cpu-moe = 10;
          threads = 8;
          ubatch-size = 512;
          lazy-mode = "on";
          override-tensor = "per_layer_token_embd=CPU";
        }
        // qwenSampling;
        # Dense 30B, only 2 KV heads: KV ~5.2 KB/token (13 full-attention
        # layers, 39 SWA capped at 2048), so 524288 ctx costs ~2.5 GB.
        # AtomicChat uncensored IQ4_XS (15.2 GB) + KV fits the 20 GB VRAM.
        meta-muse-glimmer = {
          hf = "AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ4_XS";
          n-gpu-layers = 99;
          ctx-size = 524288;
          cache-type-k = "q8_0";
          cache-type-v = "q4_0";
          threads = 8;
          ubatch-size = 512;
          reasoning-budget = 65536;
        };
      };
    };

    normandy = {
      default = "qwen4";
      models = {
        # Measured (llama.cpp 1.1.1, Metal): decode 58-67 t/s, prefill ~490 t/s
        # @16k with draft-mtp (accept 0.63-0.89). UD-IQ2_XS drops weights to
        # 13.0 GiB so KV 262k q8_0 (2.65 GiB) + MTP draft fit 24 GiB unified
        # with Safari open. 524288 ctx did NOT fit: q4_0 + MTP swapped to SSD
        # (11 t/s) and q8_0 without MTP OOMed on Metal at load.
        # cache-ram 0: default 8 GiB prompt cache swaps.
        qwen4 = {
          hf = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS";
          n-gpu-layers = 99;
          ctx-size = 262144;
          cache-type-k = "q8_0";
          cache-type-v = "q8_0";
          cache-ram = 0;
          threads = -1;
          ubatch-size = 512;
          lazy-mode = "on";
          warmup = false;
          spec-type = "draft-mtp";
          spec-draft-n-max = 2;
          override-tensor = "per_layer_token_embd=CPU";
        }
        // qwenSampling;
        # Measured (llama.cpp 7b923e6): decode 11.44 tok/s @ctx 2, 5.07 @16.5k.
        # Dense IQ3_S 11.66 GiB + KV 1.3 GiB @262k = ~13 GiB. Default cache-ram
        # 8192 keeps the prompt cache across slots (TTFT 4.1s -> 0.3s, #20574).
        meta-muse-glimmer = {
          hf = "AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ3_S";
          n-gpu-layers = 99;
          ctx-size = 262144;
          cache-type-k = "q8_0";
          cache-type-v = "q8_0";
          threads = -1;
          ubatch-size = 512;
          spec-type = "draft-dflash2";
          spec-draft-n-max = 15;
          reasoning-budget = 65536;
        };
      };
    };

    prothean = {
      default = "qwen4";
      models = {
        # ponytail: unmeasured — RTX 3060 Laptop 6 GB VRAM + 14 GiB RAM.
        # UD-IQ2_XXS 23.4 GB: PLE shard (11.5 GB) stays on SSD (lazy-mode +
        # -ot) and n-cpu-moe 28 keeps most experts in RAM. cache-ram 0: the
        # default 8 GiB prompt cache would swap; 32768 ctx keeps KV ~1 GB.
        qwen4 = {
          hf = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS";
          n-gpu-layers = 99;
          ctx-size = 32768;
          cache-type-k = "q8_0";
          cache-type-v = "q4_0";
          cache-ram = 0;
          n-cpu-moe = 28;
          threads = 8;
          ubatch-size = 256;
          lazy-mode = "on";
          spec-type = "draft-mtp";
          spec-draft-n-max = 2;
          override-tensor = "per_layer_token_embd=CPU";
          reasoning-budget = 65536;
        }
        // qwenSampling;
        # ponytail: unmeasured — dense IQ2_XXS ~8 GB: only 20 layers on the
        # 6 GB GPU, rest in RAM. cache-ram 0 for the same reason as qwen4.
        meta-muse-glimmer = {
          hf = "AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ2_XXS";
          n-gpu-layers = 20;
          ctx-size = 65536;
          cache-type-k = "q8_0";
          cache-type-v = "q4_0";
          cache-ram = 0;
          threads = 8;
          ubatch-size = 256;
          spec-type = "draft-dflash2";
          spec-draft-n-max = 15;
          reasoning-budget = 65536;
        };
      };
    };
  };

  host = hosts.${hostname} or (throw "local-ai: no models defined for host '${hostname}'");

  toIni = v: if isBool v then (if v then "true" else "false") else toString v;

  section =
    name: params:
    "[${name}]\n"
    + concatStringsSep "\n" (map (k: "${k} = ${toIni params.${k}}") (attrNames params))
    + "\n";

  sections = [
    {
      name = "*";
      params = global;
    }
  ]
  ++ map (name: {
    name = "${name}-${hostname}";
    params = host.models.${name} // {
      load-on-startup = name == host.default;
    };
  }) (attrNames host.models);
in
"version = 1\n\n" + concatStringsSep "\n" (map (s: section s.name s.params) sections)
