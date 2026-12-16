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
          # nixpkgs' -cuda only overrides cudaSupport; rocmSupport inherits the
          # global config (true on prothean for the iGPU), so the build also
          # compiles all 16 HIP arches. Pin it off like llama-cpp does.
          cuda = pkgs.stable-diffusion-cpp.override {
            cudaSupport = true;
            rocmSupport = false;
          };
        }
        .${config.stable-diffusion-cpp.gpu}
      )
    ];
  };
}
