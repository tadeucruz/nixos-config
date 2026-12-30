# Gamescope/session handled by Jovian on citadel and legion.
{ lib, pkgs, ... }:
{
  hardware = {
    xpadneo.enable = true;
  };

  programs = {
    gamemode.enable = true;

    steam = {
      enable = true;
      localNetworkGameTransfers.openFirewall = true;
      remotePlay.openFirewall = true;
      extraCompatPackages = with pkgs; [
        proton-ge-bin
        proton-cachyos-bin
      ];
    };
  };
}
