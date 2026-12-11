set -euo pipefail

usage() {
  cat <<'EOF'
usage: local-ai [model]

models:
  qwen4      Qwen4-35B-A3B MoE (citadel only, needs llama.cpp >= 1.1.1)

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

case "$model" in
  qwen4)
    if [[ "$host" != citadel ]]; then
      echo "local-ai: qwen4 is only tuned for citadel (this host: '$host')" >&2
      exit 1
    fi
    ;;
  *)
    usage >&2
    exit 1
    ;;
esac

# A stale server would keep the port and serve the old model.
if pkill -x llama-server 2>/dev/null; then
  for _ in $(seq 1 40); do
    curl -sf -o /dev/null "http://127.0.0.1:${LLAMA_ARG_PORT:-9931}/props" || break
    sleep 0.25
  done
fi

# No -np 1 here on purpose: the flags below are the command measured on the
# 7900 XT, and llama.cpp's default 4 slots split -c across them.
exec llama-server \
  -hf unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS \
  --n-gpu-layers 99 \
  --ctx-size 163840 \
  --flash-attn on \
  --cache-type-k q8_0 \
  --cache-type-v q4_0 \
  --n-cpu-moe 4 \
  --threads 8 \
  --ubatch-size 1024 \
  --load-mode mmap+mlock \
  --spec-type draft-mtp \
  --spec-draft-type-k q8_0 \
  --spec-draft-type-v q4_0 \
  --alias qwen4 \
  --jinja \
  --sleep-idle-seconds 120
