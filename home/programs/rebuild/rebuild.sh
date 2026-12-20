set -uo pipefail

usage() {
  cat <<EOF
usage: rebuild [options]

  --dry-run:  print the steps that would run and exit.
  --no-pull:  skip git pull.
  --no-clean: skip nh clean (and mas upgrade on macOS).
EOF
}

# --- options -----------------------------------------------------------------
dry_run=0 no_pull=0 no_clean=0
for arg in "$@"; do
  case "$arg" in
    -h|--help|help) usage; exit 0 ;;
    --dry-run) dry_run=1 ;;
    --no-pull) no_pull=1 ;;
    --no-clean) no_clean=1 ;;
    *) echo "rebuild: unknown option: $arg" >&2; usage; exit 2 ;;
  esac
done

host="@HOSTNAME@"
flake_dir="@FLAKE_DIR@"

log() { printf 'rebuild: %s\n' "$*"; }
err() { printf 'rebuild: %s\n' "$*" >&2; }

case "$(uname -s)" in
  Linux) is_darwin=0 ;;
  Darwin) is_darwin=1 ;;
  *) echo "rebuild: unsupported OS: $(uname -s)" >&2; exit 1 ;;
esac

steps="cd $flake_dir"
[ "$no_pull" = 0 ] && steps="$steps && git pull"
if [ "$is_darwin" = 1 ]; then
  steps="$steps && nh darwin switch -H $host"
  [ "$no_clean" = 0 ] && steps="$steps && mas upgrade && nh clean all --keep-since 4d --keep 3"
else
  steps="$steps && systemd-inhibit --what=sleep --why='Nix build' nh os switch"
  [ "$no_clean" = 0 ] && steps="$steps && nh clean all --keep-since 4d --keep 3"
fi

if [ "$dry_run" = 1 ]; then
  log "steps: $steps"
  exit 0
fi

log "running: $steps"
# ponytail: no lock — if two rebuilds run at once they simply run; rare enough.
eval "$steps"
rc=$?
if [ "$rc" != 0 ]; then
  err "rebuild failed with exit code $rc."
fi
exit "$rc"