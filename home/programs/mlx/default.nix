# MLX — Apple Silicon LLM runner (normandy only: mlx-lm is darwin-only in
# practice). `mlx-ai` serves one model on :9932 (llama.cpp keeps :9931);
# pi reaches it via the `mlx` provider in ../pi/models.json.
{ pkgs, ... }:
let
  mlx-ai = pkgs.writeShellScriptBin "mlx-ai" ''
    set -euo pipefail
    # A stale server would keep the port and serve the old model.
    pkill -x mlx_lm.server 2>/dev/null || true
    exec mlx_lm.server \
      --model mlx-community/Qwen3-30B-A3B-4bit \
      --host 127.0.0.1 \
      --port 9932
  '';
in
{
  home.packages = [
    mlx-ai
    pkgs.python3Packages.mlx-lm
  ];
}
