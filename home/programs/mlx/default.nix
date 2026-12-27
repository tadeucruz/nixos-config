# MLX — Apple Silicon LLM runner (normandy only: mlx-lm is darwin-only in
# practice). `mlx-ai` serves one model on :9932 (llama.cpp keeps :9931);
# pi reaches it via the `mlx` provider in ../pi/models.json.
{ pkgs, ... }:
let
  mlx-ai = pkgs.writeShellScriptBin "mlx-ai" ''
    set -euo pipefail
    # A stale server would keep the port and serve the old model.
    pkill -x mlx_lm.server 2>/dev/null || true
    # 2507: native 262144 ctx (base repo caps at 40960). KV 4-bit: 24 KB/token
    # @262k = ~6 GB; fp16 would be ~25 GB and swap. Prompt cache capped so
    # stale KV caches don't compete with the live one.
    exec mlx_lm.server \
      --model mlx-community/Qwen3-30B-A3B-Instruct-2507-4bit \
      --host 127.0.0.1 \
      --port 9932 \
      --kv-bits 4 \
      --kv-group-size 64 \
      --prompt-cache-size 1 \
      --prompt-cache-bytes 4G
  '';
in
{
  home.packages = [
    mlx-ai
    pkgs.python3Packages.mlx-lm
  ];
}
