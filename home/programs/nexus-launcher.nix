# Xbox / Microsoft Store launcher, packaged from the upstream AppImage
# (pinned + auto-bumped via `scripts/update.sh nexus`).
#
# Note: the Nexus game runtime is downloaded in-app (Settings → Update
# runtime) and lives outside the store, so it survives rebuilds but is wiped
# by scripts/reset-home.sh.
{
  pkgs,
  lib,
  ...
}:
{
  home.packages = [
    (import ../../modules/nexus-launcher.nix { inherit pkgs lib; })
  ];
}
