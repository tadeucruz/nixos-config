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
    ../programs/return-to-steam.nix
    ../programs/pi
    ../gaming.nix
  ];

  # Steam Input controller-as-mouse on the KDE desktop: KWin's input-emulation
  # prompt can't be answered by the controller, so never prompt for Steam.
  programs.kdeXwaylandInput.noPromptApps = [ "steam" ];

  # Controller-as-mouse counts as mouse input for KWin, so the keyboard must
  # open for mouse too — "touch" would only react to the touchscreen.
  programs.kdeVirtualKeyboard.mode = "always";

  home.stateVersion = "26.11";
}
