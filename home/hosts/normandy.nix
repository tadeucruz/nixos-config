# Home Manager config for the MacBook (normandy).
{ ... }:
{
  imports = [
    ../common/base.nix
    ../common/packages.nix
    ../common/darwin.nix
    ../programs/firefox.nix
    ../programs/ddc.nix
    ../programs/git.nix
    ../programs/starship.nix
    ../programs/fzf.nix
    ../programs/fastfetch.nix
    ../programs/zsh.nix
    ../programs/rebuild
    ../programs/tmux.nix
    ../programs/home-manager.nix
    ../programs/llama-cpp
    ../programs/stable-diffusion-cpp.nix
    ../development.nix
    ../programs/pi
    ../programs/neovim.nix
  ];

  home.stateVersion = "26.11";
}
