set -euo pipefail

usage() {
  cat <<'EOF'
usage: local-ai [model]

models:
  qwen4              Qwen4-35B-A3B MoE (llama.cpp, all hosts)
  meta-muse-glimmer  Muse-Glimmer-1.5-30B dense (llama.cpp, all hosts)
  qwen4-litert       Qwen4-35B-A3B Q2 LiteRT-LM, 256K ctx (normandy only)
  mlx                Qwen3-30B-A3B-Instruct-2507 (MLX, normandy only)

no model: mlx on normandy, meta-muse-glimmer on citadel, qwen4 elsewhere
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
  citadel|normandy|prothean) ;;
  *)
    echo "local-ai: unsupported host '$host'" >&2
    exit 1
    ;;
esac

case "$host" in
  normandy) default_model=mlx ;;
  citadel) default_model=meta-muse-glimmer ;;
  *) default_model=qwen4 ;;
esac

model="${1:-$default_model}"

if [[ "$model" != qwen4 && "$model" != meta-muse-glimmer && "$model" != mlx && "$model" != qwen4-litert ]]; then
  usage >&2
  exit 1
fi

# MLX and LiteRT-LM are Apple-only runtimes; no Linux host gets them.
if [[ ("$model" == mlx || "$model" == qwen4-litert) && "$host" != normandy ]]; then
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

# Wired limit must reset when the server exits; no exec (trap is lost on exec).
set_wired() {
  trap 'sudo sysctl iogpu.wired_limit_mb=0 >/dev/null || true' EXIT
  sudo sysctl iogpu.wired_limit_mb=22000 >/dev/null
}

if [[ "$model" == mlx ]]; then
  stop_llama_server
  kill_server 9379 -f 'litert-lm serve'
  # Model is 16384 MB; without a wired limit Metal OOMs on prefill.
  # > model, < RAM (26 GB). Needs sudo — run local-ai from a terminal.
  set_wired
  # 2507: native 262144 ctx (base repo caps at 40960). KV 4-bit: 24 KB/token
  # @262k = ~6 GB; fp16 would be ~25 GB and swap. Prompt cache capped so
  # stale KV caches don't compete with the live one.
  uvx --from mlx-lm mlx_lm.server \
    --model mlx-community/Qwen3-30B-A3B-Instruct-2507-4bit \
    --host 127.0.0.1 \
    --port 9932 \
    --kv-bits 4 \
    --kv-group-size 64 \
    --prompt-cache-size 1 \
    --prompt-cache-bytes 4G \
    --prefill-step-size 512
fi

# litert-lm-nightly lives on PyPI only; uvx pulls it like mlx-lm.
litert_lm() {
  uvx --from litert-lm-nightly litert-lm "$@"
}

if [[ "$model" == qwen4-litert ]]; then
  stop_llama_server
  kill_server 9932 -f 'mlx_lm\.server'
  # Q2 (~2.4 bpw): measured 21072 MiB GPU at 256K ctx, so the wired limit has
  # to be above that or Metal drops the residency set. 22000 also covers mlx
  # and leaves ~2.5 GiB of the 24 GiB for the system.
  # Q3 (14.1 GiB GPU) needs ~25 GiB at 256K — doesn't fit, hence Q2.
  set_wired
  # litert-lm only loads models already in its registry.
  # No grep -q: under pipefail its early exit SIGPIPEs litert-lm list and the
  # pipeline reports failure, so the import (and its differential update) would
  # run on every launch.
  if ! litert_lm list 2>/dev/null | grep -w qwen4-q2 >/dev/null; then
    litert_lm import \
      --from-huggingface-repo=litert-community/Qwen4-35B-A3B \
      qwen4-35b-a3b-q2.litertlm \
      qwen4-q2
  fi
  # serve has no --max-num-tokens flag; config.json's max_num_tokens caps the
  # KV cache (the context window), per model.
  config="${XDG_STATE_HOME:-$HOME/.local/state}/local-ai/litert-config.json"
  mkdir -p "$(dirname "$config")"
  cat >"$config" <<'EOF'
{
  "default": { "backend": "gpu", "vision_backend": "gpu" },
  "models": { "qwen4-q2": { "max_num_tokens": 262144, "thinking": true } }
}
EOF
  uvx --from litert-lm-nightly litert-lm serve \
    --host 127.0.0.1 \
    --port 9379 \
    --config "$config"
fi

kill_server 9932 -f 'mlx_lm\.server'
kill_server 9379 -f 'litert-lm serve'
stop_llama_server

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
        # ponytail: unmeasured — AtomicChat AD-IQ2_XS (24.23 GB, split shards:
        # shard 2 is the PLE table, kept on CPU via -ot). No MTP companion in
        # the repo, so no --spec-type. --parallel 1 keeps the whole ctx in one slot.
        server \
          -hf AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF:AD-IQ2_XS \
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
          --reasoning-budget 65536 \
          --alias qwen4 \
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
          --alias meta-muse-glimmer \
          --jinja
        ;;
    esac
    ;;
  normandy)
    case "$model" in
      qwen4)
        # ponytail: unmeasured — AtomicChat AD-IQ2_XXS (23.14 GB, split shards:
        # shard 2 is the PLE table, kept on SSD via --lazy-mode + -ot). No MTP
        # companion in the repo, so no --spec-type. 24 GB unified: 262144 ctx
        # costs ~8 GB KV; watch swap pressure with browser open. --no-mmproj:
        # text-only consumers (Pi) never send images; --cache-ram 2048 caps the
        # default 8 GiB prompt cache that otherwise competes with the browser.
        server \
          -hf AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF:AD-IQ2_XXS \
          --no-mmproj \
          --n-gpu-layers 99 \
          --ctx-size 262144 \
          --parallel 1 \
          --flash-attn on \
          --cache-type-k q8_0 \
          --cache-type-v q4_0 \
          --load-mode mmap \
          --lazy-mode on \
          --cache-ram 2048 \
          -ot per_layer_token_embd=CPU \
          --reasoning-budget 65536 \
          --alias qwen4 \
          --jinja
        ;;
      meta-muse-glimmer)
        # ponytail: mirrors citadel meta-muse-glimmer (unmeasured); AtomicChat
        # uncensored IQ4_XS 15.2 GB + KV ~2.5 GB @ 524288 fits the 24 GB unified.
        # --no-mmproj: text-only (Pi); --cache-ram 2048: same reasoning as qwen4.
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
          --cache-ram 2048 \
          --reasoning-budget 65536 \
          --alias meta-muse-glimmer \
          --jinja
        ;;
    esac
    ;;
  prothean)
    case "$model" in
      qwen4)
        # ponytail: unmeasured — RTX 3060 Laptop 6 GB VRAM + 14 GiB RAM. AD-IQ2_XXS
        # 23.14 GB: PLE shard (11.5 GB) stays on SSD (--lazy-mode + -ot) and
        # --n-cpu-moe 28 keeps most experts in RAM. --cache-ram 0: the default
        # 8 GiB prompt cache would swap; ctx 32768 keeps KV ~1 GB.
        server \
          -hf AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF:AD-IQ2_XXS \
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
          -ot per_layer_token_embd=CPU \
          --reasoning-budget 65536 \
          --alias qwen4 \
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
          --reasoning-budget 65536 \
          --alias meta-muse-glimmer \
          --jinja
        ;;
    esac
    ;;
esac
