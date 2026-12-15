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

  # Pin GNU awk/sed/ps by absolute path. The scan leans on BSD/GNU-shared
  # subset only (ps -axo pid=,ppid=,command=, token split, [[:space:]]),
  # but PATH resolution is environment-dependent: on NixOS `awk` may be
  # gawk or mawk, on macOS BSD awk — same script, different behavior.
  # Absolute paths make the binary under test the binary at runtime.
  awk = "${pkgs.gawk}/bin/awk";
  sed_bin = "${pkgs.gnused}/bin/sed";
  ps_bin = "${pkgs.procps.out}/bin/ps";

  rebuild = pkgs.writeShellScriptBin "rebuild" (
    builtins.replaceStrings
      [ "@HOSTNAME@" "@FLAKE_DIR@" "@FLOCK@" "@AWK@" "@SED@" "@PS@" ]
      [ hostname flakeDir flock awk sed_bin ps_bin ]
      (builtins.readFile ./rebuild.sh)
  );
in
{
  home.packages = [ rebuild ];
}
