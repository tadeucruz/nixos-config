# m1ddc — DDC/CI control of external displays on Apple Silicon.
# Hotkey mapping comes later, once the CLI is explored by hand.
{ pkgs, ... }:
{
  home.packages = [ pkgs.m1ddc ];
}
