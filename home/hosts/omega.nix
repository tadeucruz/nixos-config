# Home Manager config for the home server (omega) — CLI only.
{ ... }:
{
  imports = [
    ../common/base.nix
    ../common/packages.nix
    ../programs/git.nix
    ../programs/starship.nix
    ../programs/fzf.nix
    ../programs/fastfetch.nix
    ../programs/zsh.nix
    ../programs/rebuild
    ../programs/tmux.nix
    ../programs/home-manager.nix
    ../programs/ghostty.nix
    ../programs/pi
  ];

  home.stateVersion = "26.11";
}
