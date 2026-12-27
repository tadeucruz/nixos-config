set -euo pipefail

usage() {
  cat <<'EOF'
usage: local-ai [model]

models:
  qwen4       Qwen4-35B-A3B MoE (citadel + normandy)
  meta-muse-glimmer Muse-Glimmer-1.5-30B dense (citadel, needs llama.cpp PR #35153+)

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

if [[ "$model" != qwen4 && "$model" != meta-muse-glimmer ]]; then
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
      meta-muse-glimmer)
        # Dense 30B, only 2 KV heads: KV ~5.2 KB/token (13 full-attention layers,
        # 39 SWA capped at 2048), so 524288 ctx costs ~2.5 GB. UD-Q4_K_XL
        # (14.6 GB) + KV fits the 20 GB VRAM. --no-mmproj: nixpkgs llama.cpp's
        # mtmd doesn't know the muse-glimmer-1.5 projector yet (PR #35153);
        # drop this flag once nixpkgs catches up.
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
      *)
        usage >&2
        exit 1
        ;;
    esac
    ;;
  prothean)
    echo "local-ai: no models on prothean" >&2
    exit 1
    ;;
  *)
    echo "local-ai: unsupported host '$host'" >&2
    exit 1
    ;;
esac
