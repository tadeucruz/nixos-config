{
  config,
  pkgs,
  ...
}:
{
  home.packages = [ pkgs.huggingface-cli ];

  # `hf` reads its token from ~/.cache/huggingface/token; symlink the agenix
  # secret there so no plaintext env var is needed. Out-of-store symlink
  # because /run/agenix only exists at activation time.
  home.file.".cache/huggingface/token".source =
    config.lib.file.mkOutOfStoreSymlink "/run/agenix/hf-token";
}
