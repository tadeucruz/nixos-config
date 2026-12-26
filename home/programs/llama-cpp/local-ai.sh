set -euo pipefail

usage() {
  cat <<'EOF'
usage: local-ai [model]

models:
  qwen4       Qwen4-35B-A3B MoE (citadel + normandy, needs llama.cpp >= 1.1.1)
  qwen4-uncensored dealignai Qwen4-35B-A3B uncensored (citadel only)
  ornith-1.5  Ornith-1.5-35B-A3B MoE (citadel) / Ornith-1.5-9B (normandy)
  inkling     Inkling-2-Mini-Uncensored MoE (citadel + normandy, needs llama.cpp >= 1.1.1)
  artemis     gemma-4-E2B-it-Artemis (prothean)
  meta-muse-glimmer Muse-Glimmer-1.5-30B dense (citadel, needs llama.cpp PR #35153+)
  meta-muse-glimmer-uncensored AtomicChat Muse-Glimmer-1.5-30B uncensored (citadel only)

no model: qwen4
EOF
}

host="$(hostname -s)"

case "${1:-}" in
  -h|--help|help)
    usage
    exit 0
    ;;
esac

model="${1:-qwen4}"

if [[ "$model" != qwen4 && "$model" != qwen4-uncensored && "$model" != ornith-1.5 && "$model" != inkling && "$model" != artemis && "$model" != meta-muse-glimmer && "$model" != meta-muse-glimmer-uncensored ]]; then
  usage >&2
  exit 1
fi

# A stale server would keep the port and serve the old model.
if pkill -x llama-server 2>/dev/null; then
  for _ in $(seq 1 40); do
    curl -sf -o /dev/null "http://127.0.0.1:${LLAMA_ARG_PORT:-9931}/props" || break
    sleep 0.25
  done
fi

# systemd-inhibit only exists on the Linux hosts; on macOS this is a plain exec.
# One --api-key-file for every profile: the key lives only in the agenix file,
# never in argv or env (LLAMA_API_KEY would leak via ps on every launch).
server() {
  if command -v systemd-inhibit >/dev/null; then
    exec systemd-inhibit --what=sleep --why='llama-server running' llama-server --api-key-file /run/agenix/llama-api-key "$@"
  fi
  exec llama-server --api-key-file /run/agenix/llama-api-key "$@"
}

case "$host" in
  citadel)
    case "$model" in
      qwen4)
        # Measured on the 7900 XT with IQ3_XXS: ubatch 512 with MTP gives ~77 t/s decode, 1024 drops
        # it to ~3; --parallel 1 keeps the whole ctx in one slot (default 4 splits it).
        server \
          -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --n-cpu-moe 10 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --lazy-mode on \
          -ot per_layer_token_embd=CPU \
          --spec-type draft-mtp \
          --spec-draft-type-k q8_0 \
          --spec-draft-type-v q4_0 \
          --reasoning-budget 65536 \
          --alias qwen4 \
          --jinja
        ;;
      qwen4-uncensored)
        # ponytail: mirrors qwen4 (unmeasured on the 7900 XT); draft-mtp
        # auto-downloads the repo's mtp-* companion. IQ2_XXS is a coarser
        # quant than UD-IQ2_XS — re-tune ctx/--n-cpu-moe if VRAM is tight.
        # Generic alias (not qwen4-uncensored): clients call /v1/models/qwen4.
        server \
          -hf dealignai/Qwen4-35B-A3B-UNCENSORED-GGUF:IQ2_XXS \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --n-cpu-moe 10 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --lazy-mode on \
          -ot per_layer_token_embd=CPU \
          --spec-type draft-mtp \
          --spec-draft-type-k q8_0 \
          --spec-draft-type-v q4_0 \
          --reasoning-budget 65536 \
          --alias qwen4 \
          --jinja
        ;;
      ornith-1.5)
        # ponytail: --n-cpu-moe 10 / --ubatch-size 512 are the qwen4 values, not
        # measured for ornith; Q4_K_M is 21.7 GB so part of the MoE must stay in RAM.
        server \
          -hf ornith-ai/Ornith-1.5-35B-A3B-GGUF:Q4_K_M \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --n-cpu-moe 10 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --reasoning-budget 65536 \
          --alias ornith-1.5 \
          --jinja
        ;;
      inkling)
        # 13.34 GB model + ~2 GB KV (only 4 of 24 layers are global, 20 are SWA
        # 1024) + 0.64 mmproj stays under the 20 GB VRAM. No --spec-type:
        # dspark needs a llama.cpp build from PR #32218, not in 1.1.1.
        server \
          -hf AtomicChat/Inkling-2-Mini-Uncensored-GGUF:AD-IQ3_S \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q8_0 \
          --ubatch-size 512 \
          --load-mode mmap \
          --reasoning-budget 65536 \
          --alias inkling \
          --jinja
        ;;
      meta-muse-glimmer)
        # Dense 30B, only 2 KV heads: KV ~5.2 KB/token (13 full-attention layers,
        # 39 SWA capped at 2048), so 524288 ctx costs ~2.5 GB. UD-Q4_K_XL
        # (14.6 GB) + KV fits the 20 GB VRAM. --no-mmproj: nixpkgs llama.cpp is
        # 1.1.1 and its mtmd doesn't know the muse-glimmer-1.5 projector yet
        # (PR #35153, merged 2026-12-18); drop this flag once nixpkgs catches up.
        server \
          -hf unsloth/Muse-Glimmer-1.5-30B-GGUF:UD-Q4_K_XL \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 524288 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --reasoning-budget 65536 \
          --alias meta-muse-glimmer \
          --jinja
        ;;
      meta-muse-glimmer-uncensored)
        # ponytail: mirrors meta-muse-glimmer (unmeasured); IQ4_XS 15.2 GB
        # vs UD-Q4_K_XL 14.6 GB, so the same ctx/KV budget should fit.
        # Generic alias (not -uncensored): clients call /v1/models/meta-muse-glimmer.
        server \
          -hf AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ4_XS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 524288 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --reasoning-budget 65536 \
          --alias meta-muse-glimmer \
          --jinja
        ;;
    esac
    ;;
  normandy)
    case "$model" in
      qwen4)
        # 24 GB unified: the 11.5 GB engram stays on SSD (--lazy-mode + -ot) and
        # there is no mlock — pinning the model would swap-kill with the browser
        # open. 128K ctx: KV cache doubles to ~4 GB; watch swap pressure with
        # browser open. --no-mmproj: text-only consumers (Pi) never send images,
        # so skip the ~0.9 GB projector; --cache-ram 2048 caps the default 8 GiB
        # prompt cache that otherwise competes with the browser for RAM.
        server \
          -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 131072 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --load-mode mmap \
          --lazy-mode on \
          --cache-ram 2048 \
          -ot per_layer_token_embd=CPU \
          --spec-type draft-mtp \
          --spec-draft-n-max 2 \
          --spec-draft-type-k q8_0 \
          --spec-draft-type-v q4_0 \
          --reasoning-budget 65536 \
          --alias qwen4 \
          --jinja
        ;;
      ornith-1.5)
        # 9B Q8_0 ~9 GB model; KV cache scales with ctx. 24 GB total:
        # 9 GB model + 5 GB KV cache @ 256K ctx + 4 GB headroom for macOS/apps.
        # --no-mmproj / --cache-ram 2048: same reasoning as qwen4 above.
        server \
          -hf ornith-ai/Ornith-1.5-9B-GGUF:Q8_0 \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --load-mode mmap \
          --cache-ram 2048 \
          --reasoning-budget 65536 \
          --alias ornith-1.5 \
          --jinja
        ;;
      inkling)
        # 13.34 GB + ~1 GB KV @ 128K (20 of 24 layers are SWA 1024, only 4
        # global) fits the 18 GiB usable. --no-mmproj / --cache-ram 2048: same
        # reasoning as qwen4 above.
        server \
          -hf AtomicChat/Inkling-2-Mini-Uncensored-GGUF:AD-IQ3_S \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 131072 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q8_0 \
          --load-mode mmap \
          --cache-ram 2048 \
          --reasoning-budget 65536 \
          --alias inkling \
          --jinja
        ;;
    esac
    ;;
  prothean)
    # 6 GB VRAM + ~8.7 GiB free RAM: --cache-ram 0 because the default 8 GiB prompt
    # cache would swap; --no-mmproj because text-only is enough here.
    server \
      -hf turintech/gemma-4-E2B-it-Artemis-GGUF:Q3_K_L \
      --no-mmproj \
      --n-gpu-layers 99 \
      --ctx-size 8192 \
      --parallel 1 \
      --cache-ram 0 \
      --load-mode mmap \
      --spec-type draft-mtp \
      --alias artemis \
      --jinja
    ;;
  *)
    echo "local-ai: unsupported host '$host'" >&2
    exit 1
    ;;
esac
