{ ... }:
{
  imports = [
    ../common/base.nix
    ../common/packages.nix
    ../common/linux.nix
    ../programs/firefox.nix
    ../programs/ungoogled-chromium.nix
    ../programs/bitwarden.nix
    ../programs/git.nix
    ../programs/starship.nix
    ../programs/fzf.nix
    ../programs/fastfetch.nix
    ../programs/zsh.nix
    ../programs/rebuild
    ../programs/tmux.nix
    ../programs/home-manager.nix
    ../programs/ghostty.nix
    ../programs/llama-cpp
    ../programs/stable-diffusion-cpp.nix
    ../programs/return-to-steam.nix
    ../programs/pi
    ../gaming.nix
  ];

  llama-cpp.gpu = "rocm";
  stable-diffusion-cpp.gpu = "rocm";

  home.stateVersion = "26.11";
}
