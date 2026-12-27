# local-ai — runs the host's default local LLM (`local-ai [model]` picks
# another profile; profiles live in ./local-ai.sh). Only normandy runs MLX;
# every other profile is llama.cpp, so this needs ../llama-cpp for the binary.
{ pkgs, ... }:
let
  local-ai = pkgs.writeShellScriptBin "local-ai" (builtins.readFile ./local-ai.sh);
in
{
  home.packages = [ local-ai ];
}
