# btop links librocm_smi64.so for its AMD GPU panel only when rocmSupport is
# set. Override it here instead of nixpkgs.config.rocmSupport, which is global
# and makes every ROCm-capable package (llama-cpp, stable-diffusion-cpp, ...)
# build its HIP backend too.
{ ... }:
{
  nixpkgs.overlays = [
    (final: prev: {
      btop = prev.btop.override { rocmSupport = true; };
    })
  ];
}
