# Linux dev build; normandy gets Flutter via the Homebrew cask.
{ pkgs, ... }:
{
  home.packages = [ pkgs.flutter ];
}
