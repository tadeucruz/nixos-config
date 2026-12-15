# `rebuild` — replaces the old zsh alias. Detects a rebuild already in
# progress (nixos-upgrade.service, another rebuild, or a flake build of this
# host), follows it instead of starting a second one, and otherwise runs the
# same steps the alias did: git pull -> switch -> (mas upgrade) -> nh clean.
{
  hostname,
  username,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;

  flakeDir = if isDarwin then "/Users/${username}/nixos-config" else "/home/${username}/nixos-config";

  # No flock on stock macOS: the script falls back to an atomic mkdir lock,
  # which is enough there (no timer competing for it).
  flock = if isDarwin then "" else "${pkgs.util-linux}/bin/flock";

  rebuild = pkgs.writeShellScriptBin "rebuild" (
    builtins.replaceStrings [ "@HOSTNAME@" "@FLAKE_DIR@" "@FLOCK@" ] [ hostname flakeDir flock ] (
      builtins.readFile ./rebuild.sh
    )
  );
in
{
  home.packages = [ rebuild ];
}
