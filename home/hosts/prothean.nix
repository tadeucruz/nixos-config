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
    # ../programs/llama-cpp
    # ../programs/stable-diffusion-cpp.nix
    ../development.nix
    ../programs/pi
    ../programs/neovim.nix
    ../programs/flutter.nix
    ../programs/unsloth-desktop.nix
    ../programs/easyeffects.nix
    ../programs/godot.nix
    ../gaming.nix
  ];

  # llama-cpp.gpu = "cuda";
  # stable-diffusion-cpp.gpu = "cuda";

  home.stateVersion = "26.11";
}
