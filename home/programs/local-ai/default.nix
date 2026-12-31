# Runs llama-server in router mode; the per-host model presets live in
# ./models.nix. All profiles are llama.cpp, so this needs ../llama-cpp.
{ pkgs, hostname, ... }:
let
  modelsIni = pkgs.writeText "local-ai-models-${hostname}.ini" (
    import ./models.nix { inherit hostname; }
  );
in
{
  home.packages = [
    pkgs.writeShellScriptBin
    "local-ai"
    (builtins.readFile ./local-ai.sh)
  ];

  # The host picks its own file, so a stray copy on the wrong machine is a
  # config that cannot load anything rather than a silent wrong model.
  home.file.".config/local-ai/models.ini" = {
    source = modelsIni;
    # Router children resolve relative paths against the router's CWD.
    force = true;
  };
}
