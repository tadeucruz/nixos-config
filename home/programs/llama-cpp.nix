# llama.cpp — LLM runner (on-demand: `llama-server`; no auto-start service).
# GPU backend per host via `llama-cpp.gpu`: rocm (AMD/citadel), cuda (Nvidia/prothean),
# metal (default — darwin uses Metal automatically, Linux falls back to CPU).
# LLAMA_ARG_HOST/PORT make the server listen on 0.0.0.0:9931 so tailnet peers
# reach it; the firewall already trusts tailscale0 (modules/services/tailscale.nix),
# so LAN/external stay blocked.
#
# `local-ai <model>` picks the quant and flags for the current hostname, so the
# same command works on every machine. Single-user, so it always runs one slot
# (`-np 1`) and `-c` is the full per-request context.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  local-ai = pkgs.writeShellScriptBin "local-ai" ''
    set -euo pipefail

    usage() {
      cat <<'EOF'
    usage: local-ai [model]

    models:
      qwen3.8   Qwen3.8-27B dense, 256K context
      qwen4     Qwen4-35B-A3B MoE (needs llama.cpp >= 1.1.1)
      qwen3.5   Qwen3.5-9B dense, 256K context, embedded MTP
      ornith-1.5 Ornith-1.5 (9B, or 35B-A3B on citadel), embedded MTP

    no model: runs the host default
      citadel, normandy  qwen4 once llama.cpp >= 1.1.1, else ornith-1.5
      prothean           qwen3.5
    EOF
    }

    llama_version() {
      llama-server --version 2>&1 | sed -n 's/^version: \([0-9][0-9.]*\).*/\1/p' | head -1
    }

    version_ge() {
      [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
    }

    host="$(hostname -s)"

    case "''${1:-}" in
      -h|--help|help)
        usage
        exit 0
        ;;
    esac

    model="''${1:-}"
    if [[ -z "$model" ]]; then
      case "$host" in
        prothean) model="qwen3.5" ;;
        normandy | citadel)
          # Qwen4 needs the `qwen4` pre-tokenizer from llama.cpp 1.1.1; until the
          # nixpkgs channel ships it, the 9B/35B Ornith is the host default.
          ver="$(llama_version)"
          if [[ -n "$ver" ]] && version_ge "$ver" "1.1.1"; then
            model="qwen4"
          else
            model="ornith-1.5"
          fi
          ;;
        *)
          echo "local-ai: no default for host '$host'" >&2
          exit 1
          ;;
      esac
      echo "local-ai: default on $host -> $model" >&2
    fi

    # Thinking-mode sampling; the per-host cases below only add what differs.
    common=(
      -np 1 --jinja -fa on
      --cache-type-k q8_0 --cache-type-v q8_0
      --temp 1.0 --top-p 0.95 --top-k 20
      # Replaying the previous turns' CoT makes the model re-plan what it already
      # decided, one spiral per tool call.
      --no-reasoning-preserve
      --reasoning-budget-message "Stop analyzing; answer with what you have."
    )

    case "$model" in
      qwen3.8|qwen38|qwen3-8)
        repo="unsloth/Qwen3.8-27B-GGUF"
        case "$host" in
          citadel)
            quant="UD-Q4_K_XL"; ctx=65536
            effort="medium"; budget=3072
            extra=(--min-p 0.0)
            ;;
          normandy)
            quant="UD-Q3_K_XL"; ctx=32768
            effort="medium"; budget=2048
            extra=(--min-p 0.0)
            ;;
          prothean)
            # 6 GB VRAM + 8.7 GB free RAM: let --fit decide how much lands on the GPU.
            # 8k context keeps the KV cache small enough to fit another layer batch;
            # 512 MB of headroom is what --fit-target leaves for the driver.
            quant="UD-Q2_K_XL"; ctx=8192
            effort="low"; budget=512
            extra=(--min-p 0.0 --fit on --fit-ctx 8192 --fit-target 512)
            ;;
          *)
            echo "local-ai: no tuning for host '$host' (qwen3.8)" >&2
            exit 1
            ;;
        esac
        ;;
      qwen4|qwen-4)
        repo="unsloth/Qwen4-35B-A3B-GGUF"
        # Qwen4's template only knows xhigh/high/low/off, and it raises when
        # enable_thinking=false is paired with a non-off effort. Any server-side
        # default would break thinking-off sessions, so send no flag at all and
        # let the template fall back to its own 'high'.
        case "$host" in
          citadel)
            quant="UD-IQ3_XXS"; ctx=32768
            effort=""; budget=3072
            extra=(
              --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU
              --spec-type draft-mtp --spec-draft-n-max 2
              --fit on --fit-ctx 32768
              --min-p 0.0
            )
            ;;
          normandy)
            # Unified memory: `-ot ...=CPU` would not save anything, mmap alone does.
            quant="UD-IQ2_XS"; ctx=32768
            effort=""; budget=2048
            extra=(
              --load-mode mmap --lazy-mode on
              --spec-type draft-mtp --spec-draft-n-max 2
              --min-p 0.0
            )
            ;;
          prothean)
            # 1-bit only; small quants loop, hence min-p/presence.
            quant="UD-IQ1_S"; ctx=8192
            effort="low"; budget=512
            extra=(
              --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU
              --spec-type draft-mtp --spec-draft-n-max 2
              --fit on --fit-ctx 8192 --fit-target 512
              --min-p 0.01 --presence-penalty 1.5
            )
            ;;
          *)
            echo "local-ai: no tuning for host '$host' (qwen4)" >&2
            exit 1
            ;;
        esac
        ;;
      qwen3.5|qwen35|qwen3-5)
        # File names here don't follow the `<repo>:<quant>` convention `-hf`
        # resolves, so the exact file is named via --hf-file.
        repo="DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF"
        stem="Qwen3.5-9B-The-Defiant-Fable-Uncnr-Heretic-NEO-MAX-MTP"
        case "$host" in
          citadel)
            quant="Q5_K_M"; ctx=32768
            effort="medium"; budget=3072
            extra=(--min-p 0.0)
            ;;
          normandy)
            quant="IQ4_XS"; ctx=16384
            effort="medium"; budget=2048
            extra=(--min-p 0.0)
            ;;
          prothean)
            # IQ2_M is corrupt upstream (zeros at the start of the blob on HF), so
            # IQ3_M weights (~5.7 GB) plus KV at ~12k barely fit a 6 GB card;
            # --fit parks the overflow layers on the CPU. 12288 is the sweet
            # spot: 16384 would push KV past the 512 MB driver margin.
            quant="IQ3_M"; ctx=12288
            effort="low"; budget=512
            extra=(
              --min-p 0.0 --fit on --fit-ctx 12288 --fit-target 512 --no-mmproj
            )
            ;;
          *)
            echo "local-ai: no tuning for host '$host' (qwen3.5)" >&2
            exit 1
            ;;
        esac
        extra+=(--spec-type draft-mtp --spec-draft-n-max 2)
        alias="$repo:MTP-$quant"
        hf_file="$stem-$quant.gguf"
        ;;
      ornith-1.5|ornith15|ornith)
        # Ornith-1.5 publishes Q4 and up only, so "best model fully in VRAM" is
        # the 9B everywhere but citadel, where the 35B MoE is the best fit.
        case "$host" in
          citadel)
            repo="ornith-ai/Ornith-1.5-35B-A3B-GGUF"
            stem="Ornith-1.5-35B"
            # Native window is 256k; 1M needs YaRN at scale 4, which llama.cpp
            # applies statically to every request (the 35B card only validates
            # factor 4, so this is the documented ceiling). KV stays affordable
            # because only 10 of 41 layers are full attention.
            quant="Q4_K_M"; ctx=1048576
            effort="medium"; budget=3072
            # At 1M the KV alone is 11.4 GB, so every expert layer goes to RAM
            # (~490 MB each) and only attention + KV stay on the 20 GB card:
            # ~1.95 GB of weights + 11.4 GB of KV + ~1 GB of buffers.
            # --no-mmproj frees the 0.9 GB vision encoder this text model never uses.
            extra=(
              --min-p 0.0 --cpu-moe --no-mmproj
              --load-mode mmap --lazy-mode on
              --rope-scaling yarn --rope-scale 4 --yarn-orig-ctx 262144
            )
            no_mtp=1
            ;;
          normandy)
            # 9.8 GB of weights + 2.4 GB of KV, leaving room for macOS.
            repo="ornith-ai/Ornith-1.5-9B-GGUF"
            stem="Ornith-1.5-9B"
            quant="Q8_0"; ctx=32768
            effort="medium"; budget=2048
            extra=(--min-p 0.0)
            ;;
          prothean)
            # 5.8 GB of weights + 0.3 GB of KV at 4k: the only Ornith that fits.
            repo="ornith-ai/Ornith-1.5-9B-GGUF"
            stem="Ornith-1.5-9B"
            quant="Q4_K_M"; ctx=4096
            effort="low"; budget=512
            extra=(
              --min-p 0.0 --fit on --fit-ctx 4096 --fit-target 512 --no-mmproj
            )
            ;;
          *)
            echo "local-ai: no tuning for host '$host' (ornith-1.5)" >&2
            exit 1
            ;;
        esac
        # The draft would need a second 1M KV cache, so citadel skips MTP.
        if [[ -z "''${no_mtp:-}" ]]; then
          extra+=(--spec-type draft-mtp --spec-draft-n-max 2)
        fi
        hf_file="$stem-$quant.gguf"
        ;;
      *)
        usage >&2
        exit 1
        ;;
    esac

    alias="''${alias:-$repo:$quant}"
    # `--hf repo:quant` only resolves files named after the repo; these are not.
    hf=(-hf "$alias")
    if [[ -n "''${hf_file:-}" ]]; then
      hf=(--hf-repo "$repo" --hf-file "$hf_file")
    fi

    # Qwen4 needs the `qwen4` pre-tokenizer, added in llama.cpp 1.1.1.
    if [[ "$model" == qwen4* ]]; then
      ver="$(llama_version)"
      if [[ -n "$ver" ]] && ! version_ge "$ver" "1.1.1"; then
        echo "local-ai: llama.cpp $ver cannot load Qwen4 (unknown pre-tokenizer 'qwen4'); need >= 1.1.1" >&2
        exit 1
      fi
    fi

    # A stale server would keep the port and serve the old model.
    if pkill -x llama-server 2>/dev/null; then
      for _ in $(seq 1 40); do
        curl -sf -o /dev/null "http://127.0.0.1:''${LLAMA_ARG_PORT:-9931}/props" || break
        sleep 0.25
      done
    fi

    echo "local-ai: $host -> $alias (ctx $ctx''${effort:+, effort $effort}''${budget:+, think budget $budget})" >&2
    exec llama-server "''${hf[@]}" -c "$ctx" "''${common[@]}" "''${extra[@]}" \
      ''${effort:+--reasoning-effort "$effort"} ''${budget:+--reasoning-budget "$budget"} \
      --alias "$alias"
  '';
in
{
  options.llama-cpp.gpu = lib.mkOption {
    type = lib.types.enum [
      "metal"
      "rocm"
      "cuda"
    ];
    default = "metal";
    description = "llama.cpp GPU backend: metal (darwin/CPU), rocm (AMD), cuda (Nvidia).";
  };

  config = {
    home.packages = [
      local-ai
      (
        {
          metal = pkgs.llama-cpp;
          # `rocmSupport`/`cudaSupport` default to `config.*`, which is global
          # (prothean enables rocmSupport for the iGPU), so pin both per host —
          # otherwise the CUDA build also gets the HIP backend and the AMD iGPU
          # shows up as a device.
          rocm = pkgs.llama-cpp.override {
            cudaSupport = false;
            rocmSupport = true;
          };
          cuda = pkgs.llama-cpp.override {
            cudaSupport = true;
            rocmSupport = false;
          };
        }
        .${config.llama-cpp.gpu}
      )
    ];

    home.sessionVariables = {
      LLAMA_ARG_HOST = lib.mkDefault "0.0.0.0";
      LLAMA_ARG_PORT = lib.mkDefault "9931";
    };
  };
}
