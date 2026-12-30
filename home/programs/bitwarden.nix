# nixpkgs ships the official Electron app (flatpak gone).
# SSH_AUTH_SOCK points at the desktop app's agent socket (native path).
{ pkgs, ... }:
{
  home.packages = [ pkgs.bitwarden-desktop ];

  home.sessionVariables.SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";
}
