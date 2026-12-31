# Runs llama-server in router mode; the per-host model presets live in
# ./models.nix. All profiles are llama.cpp, so this needs ../llama-cpp.
{ pkgs, hostname, ... }:
let
  modelsIni = pkgs.writeText "local-ai-models-${hostname}.ini" (
    import ./models.nix { inherit hostname; }
  );
  local-ai = pkgs.writeShellScriptBin "local-ai" (builtins.readFile ./local-ai.sh);
in
{
  home.packages = [ local-ai ];

  # Read-only link into the store: a copy from another host would load models
  # this machine cannot fit, so force keeps the link instead of a stale file.
  home.file.".config/local-ai/models.ini" = {
    source = modelsIni;
    force = true;
  };
}
