# Ghostty advertises TERM=xterm-ghostty; Linux needs the matching terminfo or
# ncurses apps (tmux, htop) and shell init fail. On darwin the Ghostty app
# already ships it.
{ pkgs, ... }:
{
  home.packages = [ pkgs.ghostty.terminfo ];
}
