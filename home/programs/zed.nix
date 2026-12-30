# Linux only: normandy's Zed comes from the Homebrew cask.
# Config stays at ~/.config/zed on both platforms (XDG on darwin).
#
# Gated here instead of in home/development.nix: `imports` cannot depend on
# `pkgs` (infinite recursion), the option value can.
{ lib, pkgs, ... }:
{
  programs.zed-editor.enable = !pkgs.stdenv.hostPlatform.isDarwin;
}
