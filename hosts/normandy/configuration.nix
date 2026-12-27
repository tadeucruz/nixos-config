{ username, hostname, ... }:
{
  imports = [
    ../../modules/common/darwin.nix
    ../../modules/darwin/nix-homebrew.nix
    ../../modules/darwin/xcode.nix
    ../../modules/darwin/openssh.nix
    ../../modules/services/agenix.nix
    ../../modules/normandy.nix
    ../../homebrew/common.nix
    ../../homebrew/normandy.nix
    ../../homebrew/development.nix
  ];

  # GEOS 3.14.1 unit-geom-Envelope fails under clang (libgeos/geos#1206):
  # spurious FE_INVALID. Library itself is fine (507/508 pass).
  nixpkgs.overlays = [
    (final: prev: {
      geos = prev.geos.overrideAttrs (old: {
        doCheck = false;
      });
    })
  ];

  networking.hostName = hostname;

  system.stateVersion = 7;
  system.primaryUser = username;
}
