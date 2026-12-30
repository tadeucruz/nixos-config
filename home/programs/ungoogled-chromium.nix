# Linux only in nixpkgs.
{ pkgs, ... }:
{
  home.packages = [ pkgs.ungoogled-chromium ];
}
