# Manual update wrapper: git pull -> switch -> nh clean. No timers/locking.
{
  hostname,
  username,
  pkgs,
  ...
}:
let
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  flakeDir = if isDarwin then "/Users/${username}/nixos-config" else "/home/${username}/nixos-config";

  rebuild = pkgs.writeShellScriptBin "rebuild" (
    builtins.replaceStrings [ "@HOSTNAME@" "@FLAKE_DIR@" ] [ hostname flakeDir ] (
      builtins.readFile ./rebuild.sh
    )
  );
in
{
  home.packages = [ rebuild ];
}
