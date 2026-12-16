# stable-diffusion.cpp — diffusion model runner (on-demand: `sd`; no auto-start service).
# GPU backend per host via `stable-diffusion-cpp.gpu`: metal (darwin/aarch64 —
# the nixpkgs build enables Metal by default there, no override needed),
# rocm (AMD/citadel), cuda (Nvidia/prothean).
# Model files (checkpoints/VAE/LoRA) are fetched by the user, not declared in the repo.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stable-diffusion-cpp.gpu = lib.mkOption {
    type = lib.types.enum [
      "metal"
      "rocm"
      "cuda"
    ];
    default = "metal";
    description = "stable-diffusion.cpp GPU backend: metal (darwin/CPU), rocm (AMD), cuda (Nvidia).";
  };

  config = {
    home.packages = [
      (
        {
          metal = pkgs.stable-diffusion-cpp;
          rocm = pkgs.stable-diffusion-cpp-rocm;
          cuda = pkgs.stable-diffusion-cpp-cuda.overrideAttrs (old: {
            makeFlags = [ "-j1" ];
          });
        }
        .${config.stable-diffusion-cpp.gpu}
      )
    ];
  };
}
