# Nexus Launcher — Xbox / Microsoft Store launcher for Linux, packaged from the
# upstream AppImage in modules/nexus-launcher.nix (pinned + auto-bumped via
# `scripts/update.sh nexus`, surfaced by the update workflow).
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
