set -euo pipefail

usage() {
  cat <<'EOF'
usage: local-ai [model]

models:
  qwen4              Qwen4-35B-A3B MoE (llama.cpp, all hosts)
  meta-muse-glimmer  Muse-Glimmer-1.5-30B dense (llama.cpp, all hosts)

no model: meta-muse-glimmer on citadel, qwen4 elsewhere
The server alias is "<model>-$host" (e.g. qwen4-citadel) so OmniRoute
entries stay unique per machine.
EOF
}

host="$(hostname -s)"

case "${1:-}" in
  -h|--help|help)
    usage
    exit 0
    ;;
esac

case "$host" in
  citadel|prothean|normandy) ;;
  *)
    echo "local-ai: unsupported host '$host'" >&2
    exit 1
    ;;
esac

case "$host" in
  citadel) default_model=meta-muse-glimmer ;;
  *) default_model=qwen4 ;;
esac

model="${1:-$default_model}"

if [[ "$model" != qwen4 && "$model" != meta-muse-glimmer ]]; then
  usage >&2
  exit 1
fi

# Stale servers would keep their port and serve the old model.
wait_down() {
  for _ in $(seq 1 40); do
    curl -sf -o /dev/null "http://127.0.0.1:$1/props" 2>/dev/null || curl -sf -o /dev/null "http://127.0.0.1:$1/v1/models" 2>/dev/null || return 0
    sleep 0.25
  done
  return 1
}

# kill_server <port> <pkill args...>: SIGTERM, wait, SIGKILL, wait, fail loud.
kill_server() {
  local port="$1"; shift
  pkill "$@" 2>/dev/null || true
  if ! wait_down "$port"; then
    pkill -KILL "$@" 2>/dev/null || true
    wait_down "$port" || { echo "local-ai: server still up on :$port" >&2; exit 1; }
  fi
}

stop_llama_server() {
  kill_server "${LLAMA_ARG_PORT:-9931}" -x llama-server
}

stop_llama_server

# systemd-inhibit only exists on the Linux hosts; on macOS this is a plain exec.
# One --api-key-file for every profile: the key lives only in the agenix file,
# never in argv or env (LLAMA_API_KEY would leak via ps on every launch).
server() {
  # -hf downloads anonymously and gets 429'd from shared IPs; HF_TOKEN is the
  # env var llama.cpp reads (arg.cpp --hf-token). Env instead of --hf-token so
  # the token never shows up in argv / ps.
  if [ -r /run/agenix/hf-token ]; then
    export HF_TOKEN="$(cat /run/agenix/hf-token)"
  fi
  if command -v systemd-inhibit >/dev/null; then
    exec systemd-inhibit --what=sleep --why='llama-server running' llama-server --api-key-file /run/agenix/llama-api-key "$@"
  fi
  exec llama-server --api-key-file /run/agenix/llama-api-key "$@"
}

case "$host" in
  citadel)
    case "$model" in
      qwen4)
        # ponytail: Qwen4-35B-A3B UD3.5 UD-IQ3_XXS (28.7 GB download,
        # 17.2 GB resident: engram IQ4_NL 11.5 GB lazy on SSD via mmap +
        # -ot PLE=CPU). Measured (llama.cpp 1.2.0): prefill ~1480 t/s, decode
        # ~56 t/s @512k ctx. q4_0 K shrinks KV 512k 4.06 -> 2.81 GB, so only
        # --n-cpu-moe 10 (~3.6 GB experts) stays on RAM. No --spec-type
        # draft-mtp: MTP draft context + cuBLAS workspace OOM at 20 GB here.
        # To retry MTP, drop to --ctx-size 262144 first.
        server \
          -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ3_XXS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 524288 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q4_0 \
          --cache-type-v q4_0 \
          --n-cpu-moe 10 \
          --threads 8 \
          --ubatch-size 512 \
          --load-mode mmap \
          --lazy-mode on \
          -ot per_layer_token_embd=CPU \
          --temp 1.0 \
          --top-p 0.95 \
          --top-k 20 \
          --min-p 0.0 \
          --presence-penalty 0.0 \
          --repeat-penalty 1.0 \
          --alias "qwen4-$host" \
          --jinja
        ;;
      meta-muse-glimmer)
        # Dense 30B, only 2 KV heads: KV ~5.2 KB/token (13 full-attention layers,
        # 39 SWA capped at 2048), so 524288 ctx costs ~2.5 GB. AtomicChat
        # uncensored IQ4_XS (15.2 GB) + KV fits the 20 GB VRAM.
        # --no-mmproj: nixpkgs llama.cpp's mtmd doesn't know the
        # muse-glimmer-1.5 projector yet (PR #35153); drop once it catches up.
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
          --alias "meta-muse-glimmer-$host" \
          --jinja
        ;;
    esac
    ;;
  normandy)
    case "$model" in
      qwen4)
        # Measured (llama.cpp 1.1.1, Metal): decode 58-67 t/s, prefill ~490 t/s
        # @16k with draft-mtp (accept 0.63-0.89). UD-IQ2_XS drops weights to
        # 13.0 GiB so KV 262k q8_0 (2.65 GiB) + MTP draft fit 24 GiB unified
        # with Safari open. 524288 ctx did NOT fit: q4_0 + MTP swapped to SSD
        # (11 t/s) and q8_0 without MTP OOMed on Metal at load.
        # --cache-ram 0: default 8 GiB prompt cache swaps.
        server \
          -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q8_0 \
          --cache-ram 0 \
          --threads -1 \
          --ubatch-size 512 \
          --load-mode mmap \
          --lazy-mode on \
          --no-warmup \
          --spec-type draft-mtp \
          --spec-draft-n-max 2 \
          -ot per_layer_token_embd=CPU \
          --temp 1.0 \
          --top-p 0.95 \
          --top-k 20 \
          --min-p 0.0 \
          --presence-penalty 0.0 \
          --repeat-penalty 1.0 \
          --alias "qwen4-$host" \
          --jinja
        ;;
      meta-muse-glimmer)
        # Measured (llama.cpp 7b923e6): decode 11.44 tok/s @ctx 2, 5.07 @16.5k.
        # Dense IQ3_S 11.66 GiB + KV 1.3 GiB @262k (5.2 KB/token, 13 full-attn
        # layers) = ~13 GiB. --no-mmproj: text-only. --cache-ram default 8192:
        # prompt cache across slots (TTFT 4.1s→0.3s in llama.cpp #20574).
        server \
          -hf AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ3_S \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q8_0 \
          --threads -1 \
          --ubatch-size 512 \
          --load-mode mmap \
          --spec-type draft-dflash2 \
          --spec-draft-n-max 15 \
          --reasoning-budget 65536 \
          --alias "meta-muse-glimmer-$host" \
          --jinja
        ;;
    esac
    ;;
  prothean)
    case "$model" in
      qwen4)
        # ponytail: unmeasured — RTX 3060 Laptop 6 GB VRAM + 14 GiB RAM. UD-IQ2_XXS
        # 23.4 GB: PLE shard (11.5 GB) stays on SSD (--lazy-mode + -ot) and
        # --n-cpu-moe 28 keeps most experts in RAM. --cache-ram 0: the default
        # 8 GiB prompt cache would swap; ctx 32768 keeps KV ~1 GB.
        server \
          -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 32768 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --n-cpu-moe 28 \
          --threads 8 \
          --ubatch-size 256 \
          --load-mode mmap \
          --lazy-mode on \
          --cache-ram 0 \
          --spec-type draft-mtp \
          --spec-draft-n-max 2 \
          -ot per_layer_token_embd=CPU \
          --temp 1.0 \
          --top-p 0.95 \
          --top-k 20 \
          --min-p 0.0 \
          --presence-penalty 0.0 \
          --repeat-penalty 1.0 \
          --reasoning-budget 65536 \
          --alias "qwen4-$host" \
          --jinja
        ;;
      meta-muse-glimmer)
        # ponytail: unmeasured — dense IQ2_XXS ~8 GB: only 20 layers on the
        # 6 GB GPU, rest in RAM. --no-mmproj: text-only; --cache-ram 0: same
        # reasoning as qwen4.
        server \
          -hf AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ2_XXS \
          --no-mmproj \
          --n-gpu-layers 20 \
          --ctx-size 65536 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --threads 8 \
          --ubatch-size 256 \
          --load-mode mmap \
          --cache-ram 0 \
          --spec-type draft-dflash2 \
          --spec-draft-n-max 15 \
          --reasoning-budget 65536 \
          --alias "meta-muse-glimmer-$host" \
          --jinja
        ;;
    esac
    ;;
esac
