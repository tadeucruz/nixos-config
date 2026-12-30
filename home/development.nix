# Editors gate themselves off on darwin: normandy uses Homebrew casks so
# their own updaters work.
{
  imports = [
    ./programs/go.nix
    ./programs/java.nix
    ./programs/nodejs.nix
    ./programs/nixd.nix
    ./programs/vscodium.nix
    ./programs/zed.nix
  ];
}
