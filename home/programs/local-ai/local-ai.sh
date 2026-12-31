set -euo pipefail

ini="${XDG_CONFIG_HOME:-$HOME/.config}/local-ai/models.ini"
if [ ! -r "$ini" ]; then
  echo "local-ai: no preset at $ini (run home-manager activation)" >&2
  exit 1
fi

# Stale servers would keep their port and serve the old model list.
wait_down() {
  for _ in $(seq 1 40); do
    curl -sf -o /dev/null "http://127.0.0.1:$1/props" 2>/dev/null || curl -sf -o /dev/null "http://127.0.0.1:$1/v1/models" 2>/dev/null || return 0
    sleep 0.25
  done
  return 1
}

pkill -x llama-server 2>/dev/null || true
if ! wait_down "${LLAMA_ARG_PORT:-9931}"; then
  pkill -KILL -x llama-server 2>/dev/null || true
  wait_down "${LLAMA_ARG_PORT:-9931}" || { echo "local-ai: server still up on :${LLAMA_ARG_PORT:-9931}" >&2; exit 1; }
fi

# -hf downloads anonymously and gets 429'd from shared IPs; HF_TOKEN is the
# env var llama.cpp reads (arg.cpp --hf-token). Env instead of --hf-token so
# the token never shows up in argv / ps. Router children inherit it.
if [ -r /run/agenix/hf-token ]; then
  export HF_TOKEN="$(cat /run/agenix/hf-token)"
fi

# One --api-key-file for the router: the key lives only in the agenix file,
# never in argv or env (LLAMA_API_KEY would leak via ps on every launch).
args=(--models-preset "$ini" --models-max 1 --api-key-file /run/agenix/llama-api-key)

# systemd-inhibit only exists on the Linux hosts; on macOS this is a plain exec.
if command -v systemd-inhibit >/dev/null; then
  exec systemd-inhibit --what=sleep --why='llama-server running' llama-server "${args[@]}"
fi
exec llama-server "${args[@]}"
