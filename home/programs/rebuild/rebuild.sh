set -uo pipefail

usage() {
  cat <<EOF
usage: rebuild [options]

  --wait/--follow (default when busy):
     inform about the running build, follow its log/process until
     it finishes, and exit with its result. No second rebuild runs.

  --dry-run:
     print the detected state and the steps that would run.

  --force:
     skip process detection and start anyway. The shared lock is still
     honored: if nixos-upgrade.service (or another rebuild) holds it,
     exit 75 instead of following.

  --no-pull: skip git pull.
  --no-clean: skip nh clean (and mas upgrade).
EOF
}

# --- options -----------------------------------------------------------------
dry_run=0 force=0 no_pull=0 no_clean=0
for arg in "$@"; do
  case "$arg" in
    -h|--help|help) usage; exit 0 ;;
    --dry-run) dry_run=1 ;;
    --force) force=1 ;;
    --no-pull) no_pull=1 ;;
    --no-clean) no_clean=1 ;;
    --wait|--follow) ;; # default busy behavior
    *) echo "rebuild: unknown option: $arg" >&2; usage; exit 2 ;;
  esac
done

os="$(uname -s)"
case "$os" in
  Linux) is_darwin=0 ;;
  Darwin) is_darwin=1 ;;
  *) echo "rebuild: unsupported OS: $os" >&2; exit 1 ;;
esac

host="@HOSTNAME@"
flake_dir="@FLAKE_DIR@"
flock_bin="@FLOCK@"
awk_bin="@AWK@"
sed_bin="@SED@"
ps_bin="@PS@"
service="nixos-upgrade.service"
if [ "$is_darwin" = 1 ]; then
  lock_file="${TMPDIR:-/tmp}/nixos-config-rebuild.lock"
else
  lock_file="/run/lock/nixos-config-rebuild.lock"
fi
lock_dir="${lock_file}.d"

log() { printf 'rebuild: %s\n' "$*"; }
err() { printf 'rebuild: %s\n' "$*" >&2; }

FOLLOW_PID=""
lock_kind=""
lock_error=""

release_lock() {
  if [ "$lock_kind" = flock ]; then
    "$flock_bin" -u 9 2>/dev/null || true
    exec 9>&- || true
  elif [ "$lock_kind" = mkdir ]; then
    # Only remove our own lock: another rebuild may have taken over.
    if [ -f "$lock_dir/pid" ] && [ "$(cat "$lock_dir/pid" 2>/dev/null)" = "$$" ]; then
      rm -rf "$lock_dir"
    fi
  fi
  lock_kind=""
}

cleanup() {
  [ -n "$FOLLOW_PID" ] && kill "$FOLLOW_PID" 2>/dev/null
  release_lock
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# --- locking (shared with nixos-upgrade.service on Linux) --------------------
# flock locks live on the open file description, so holding fd 9 open keeps
# the lock for the whole run; the EXIT trap closes it.
# Returns 0 acquired, 1 held by someone else, 2 lock unusable (no permission).
# Distinguishing 2 matters: chasing a contended lock forever looks identical
# to chasing a lockfile this user can never create.
acquire_lock() {
  if [ -n "$flock_bin" ] && [ -x "$flock_bin" ]; then
    if ! (>>"$lock_file") 2>/dev/null; then
      lock_error="cannot open lock file $lock_file — fix: sudo touch $lock_file && sudo chmod 0666 $lock_file"
      return 2
    fi
    exec 9>>"$lock_file"
    if "$flock_bin" -n 9; then
      lock_kind=flock
      return 0
    fi
    exec 9>&-
    return 1
  fi
  # ponytail: mkdir is atomic on every FS; use it only where flock is absent
  # (stock macOS), and reclaim it when the recorded owner is dead.
  if mkdir "$lock_dir" 2>/dev/null; then
    printf '%s\n' "$$" >"$lock_dir/pid"
    lock_kind=mkdir
    return 0
  fi
  if [ ! -d "$lock_dir" ]; then
    lock_error="cannot create lock dir $lock_dir — fix: check write permission on $(dirname "$lock_dir")"
    return 2
  fi
  if [ -f "$lock_dir/pid" ]; then
    local old_pid
    old_pid="$(cat "$lock_dir/pid" 2>/dev/null || true)"
    if [ -n "$old_pid" ] && ! kill -0 "$old_pid" 2>/dev/null; then
      rm -rf "$lock_dir"
      if mkdir "$lock_dir" 2>/dev/null; then
        printf '%s\n' "$$" >"$lock_dir/pid"
        lock_kind=mkdir
        return 0
      fi
    fi
  fi
  return 1
}

# --- detection ---------------------------------------------------------------
# Matching is deliberately narrow: the rebuild entry points plus a flake
# build of this host, never a bare `nix build` (plan decision).

proc_cmdline() {
  if [ -r "/proc/$1/cmdline" ]; then
    tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null | "$sed_bin" 's/[[:space:]]*$//'
  else
    "$ps_bin" -p "$1" -o command= 2>/dev/null | "$sed_bin" 's/^[[:space:]]*//'
  fi
}

proc_start() {
  if [ -r "/proc/$1/stat" ]; then
    awk '{print $22}' "/proc/$1/stat" 2>/dev/null
  else
    "$ps_bin" -p "$1" -o lstart= 2>/dev/null | "$sed_bin" 's/^ *//;s/ *$//'
  fi
}

# A process counts as a rebuild if its cmdline matches one of the entry
# points (or a flake build of this host). $$ and ancestors are excluded:
# this very scan would otherwise match itself.
is_rebuild_cmd() {
  local cmd="$1" word
  case " $cmd " in
    *" nh os "*|*" nh darwin "*|*" nixos-rebuild "*|*" darwin-rebuild "*) return 0 ;;
  esac
  for word in nh nixos-rebuild darwin-rebuild; do
    case "$cmd" in
      "$word "*|*/"$word "*) return 0 ;;
    esac
  done
  case "$cmd" in
    *"nix build"*"#$host"*) return 0 ;;
    *"nix build"*"nixosConfigurations.$host"*) return 0 ;;
    *"nix build"*"darwinConfigurations.$host"*) return 0 ;;
  esac
  return 1
}

# Prints: pid<TAB>start<TAB>cmdline
scan_rebuilds() {
  # One ps snapshot; awk does the filtering (a per-pid loop took ~40s on
  # macOS with 700+ procs, slow enough that the build ended mid-scan).
  # The awk program text itself contains the search patterns, so the scan
  # would match itself (its cmdline carries them). Filter in awk: exclude
  # every process whose ppid is $self (our children in the pipeline:
  # ps/awk) or whose pid is in the ancestor set. Real rebuilds are never
  # our direct children at scan time (started elsewhere).
  # BASHPID, not $$: inside $(...) / pipelines $$ still expands to the
  # main shell pid in some shells, while BASHPID is the subshell that
  # actually runs ps/awk — ppid comparisons must use the real parent.
  local self=${BASHPID:-$$} parent=$PPID
  # Ancestor set in ONE ps snapshot (was: a ps per ancestor, which also
  # forked subshells whose $$ pointed at the wrong shell). Pipeline
  # children (ps/awk) are excluded by ppid == self; ancestors by pid=set.
  local ancestors=" $self $parent "
  ancestors="$ancestors$(  "$ps_bin" -axo pid=,ppid= 2>/dev/null | "$awk_bin" -v start="$PPID" '
    BEGIN { cur = start }
    { pp[$1] = $2 }
    END { while (cur != 1 && cur != 0 && cur != "") { cur = pp[cur]; if (cur != 1 && cur != 0 && cur != "") print cur } }' | tr '\n' ' ')"
  case "$ancestors" in *" "*) ;; *) ancestors="$ancestors " ;; esac
  "$ps_bin" -axo pid=,ppid=,command= 2>/dev/null | "$awk_bin" -v host="$host" -v self="$self" -v ancestors="$ancestors" '
    {
      pid = $1; ppid = $2
      if (ppid == self) next
      if (index(ancestors, " " pid " ")) next
      sub(/^[[:space:]]*[0-9]+[[:space:]]+[0-9]+[[:space:]]+/, "", $0)
      cmd = $0
      n = split(cmd, w, /[[:space:]]+/)
      for (i = 1; i <= n; i++) {
        base = w[i]; sub(/.*\//, "", base)
        if (base == "nh" && (w[i+1] == "os" || w[i+1] == "darwin")) { print pid "\t" ppid "\t" cmd; next }
        if (base == "nixos-rebuild" || base == "darwin-rebuild") { print pid "\t" ppid "\t" cmd; next }
      }
      if (cmd ~ "nix build" && (index(cmd, "#" host) || index(cmd, "nixosConfigurations." host) || index(cmd, "darwinConfigurations." host))) print pid "\t" ppid "\t" cmd
    }' | while IFS="$(printf '\t')" read -r pid ppid cmd; do
    [ -n "$pid" ] || continue
    printf '%s\t%s\t%s\n' "$pid" "$(proc_start "$pid")" "$cmd"
  done
}

is_ancestor_of_self() {
  # Kept for the $PPID chain check inside wait loops; scan filters in awk.
  local target="$1" p
  [ "$target" = "$$" ] && return 0
  p="$PPID"
  while [ -n "$p" ] && [ "$p" != 0 ] && [ "$p" != 1 ]; do
    [ "$p" = "$target" ] && return 0
    p="$("$ps_bin" -p "$p" -o ppid= 2>/dev/null | tr -d ' ')"
  done
  return 1
}

# poll check inline in wait_for_pids

fmt_elapsed() {
  local s=$1
  if [ "$s" -ge 3600 ]; then printf '%sh%02dm' $((s/3600)) $((s%3600/60));
  elif [ "$s" -ge 60 ]; then printf '%sm%02ds' $((s/60)) $((s%60));
  else printf '%ss' "$s"; fi
}

wait_for_pids() {
  # wait_for_pids <records>: poll until none survive. Exit of the
  # *follow* (Ctrl-C) is handled by the trap; the build keeps running.
  local records="$1" t0 now alive pid start cmd
  t0=$(date +%s)
  while :; do
    alive=""
    printf '%s\n' "$records" | while IFS="$(printf '\t')" read -r pid start cmd; do
      [ -n "$pid" ] || continue
      cur="$(proc_cmdline "$pid")"
      [ -n "$cur" ] || continue
      if [ "$is_darwin" = 1 ] && [ -n "$start" ] && [ "$(proc_start "$pid")" != "$start" ]; then
        continue
      fi
      printf '%s\n' "$pid"
    done > /tmp/.rebuild-alive.$$
    alive="$(cat /tmp/.rebuild-alive.$$ 2>/dev/null)"
    rm -f /tmp/.rebuild-alive.$$
    [ -z "$alive" ] && return 0
    now=$(date +%s)
    printf '\rrebuild: waiting... elapsed %s   ' "$(fmt_elapsed $((now-t0)))" >&2
    sleep 5
  done
}


# Holder invisible to scan_rebuilds (e.g. in git-pull/clean phase, or a
# `systemd-inhibit` wrapper whose cmdline hides nh): poll the lock itself.
# Returns 0 when we now own it, 2 when the lock is unusable; if the holder
# becomes visible it follows it and exits with the holder's result.
# Ctrl-C (trap) stops the wait, not the holder.
wait_for_lock() {
  local t0 now n=0
  t0=$(date +%s)
  log "lock held (holder not visible yet — may be in git pull/clean phase)."
  log "Waiting for the lock (Ctrl-C stops waiting, not the holder)..."
  while :; do
    acquire_lock
    case $? in
      0)
        now=$(date +%s)
        log "lock acquired after $(fmt_elapsed $((now-t0))). proceeding."
        return 0
        ;;
      2) err "$lock_error"; return 2 ;;
    esac
    # holder may have just become visible; surface it once
    if [ $((n % 6)) = 0 ]; then
      kind="$(report_busy)"
      case "$kind" in
        service) log "holder identified: $service (following for a bit)"; follow_service; exit $? ;;
        manual)
          records="$(busy_records)"
          log "holder identified:"
          printf '%s\n' "$records" >&2
          follow_manual "$(printf '%s' "$records")"
          exit $?
          ;;
      esac
    fi
    n=$((n+1))
    now=$(date +%s)
    printf '\rrebuild: waiting for lock... elapsed %s   ' "$(fmt_elapsed $((now-t0)))" >&2
    sleep 5
  done
}

# --- follow modes ------------------------------------------------------------

follow_service() {
  local main_pid state result code
  main_pid="$(systemctl show -p MainPID --value "$service" 2>/dev/null || echo 0)"
  if [ -n "$main_pid" ] && [ "$main_pid" != 0 ]; then
    local cmd start
    cmd="$(proc_cmdline "$main_pid")"
    start="$(proc_start "$main_pid")"
    log "nixos-upgrade.service is running (pid $main_pid${cmd:+: $cmd})."
  else
    log "nixos-upgrade.service is running."
  fi
  log "Following: journalctl -fu $service"
  log "Stop it with: sudo systemctl stop $service"
  if journalctl -fu "$service" </dev/null & then
    FOLLOW_PID=$!
  else
    FOLLOW_PID=""
  fi
  if [ -n "$FOLLOW_PID" ]; then
    # journalctl -f exits when it is killed (Ctrl-C trap) or gets EOF;
    # when the service ends it keeps following, so stop with it.
    while kill -0 "$FOLLOW_PID" 2>/dev/null; do
      state="$(systemctl is-active "$service" 2>/dev/null || true)"
      case "$state" in active|activating|deactivating) ;; *) break ;; esac
      sleep 2
    done
    kill "$FOLLOW_PID" 2>/dev/null
    wait "$FOLLOW_PID" 2>/dev/null
    FOLLOW_PID=""
  else
    log "Cannot read the journal without sudo; polling the service instead:"
    log "  sudo journalctl -fu $service"
    while [ "$(systemctl is-active "$service" 2>/dev/null || true)" = active ]; do
      sleep 5
    done
  fi
  result="$(systemctl show -p Result --value "$service" 2>/dev/null || echo unknown)"
  code="$(systemctl show -p ExecMainStatus --value "$service" 2>/dev/null || echo 0)"
  case "$result" in
    success|"") log "$service finished successfully."; return 0 ;;
    *) err "$service ended with result=$result (exit $code)."; return 1 ;;
  esac
}

follow_manual() {
  # follow_manual <records> — one string, lines are pid<TAB>start<TAB>cmdline
  local records="$1" first_pid first_cmd start rec
  first_pid="$(printf '%s' "$records" | head -1 | cut -f1)"
  first_cmd="$(printf '%s' "$records" | head -1 | cut -f3)"
  log "another rebuild is already running (pid $first_pid${first_cmd:+: $first_cmd})."
  log "Following it (Ctrl-C stops following, not the build). No second rebuild will run."
  printf '%s\n' "$records" | while IFS="$(printf '\t')" read -r pid start cmd; do
    [ -n "$pid" ] && printf '  pid %s: %s\n' "$pid" "$cmd" >&2
  done
  [ "$is_darwin" = 1 ] && log "Tip: tail its output in the other terminal; here we only poll."
  wait_for_pids "$records"
  log "the running build finished; exiting without starting another."
}

report_busy() {
  if [ "$is_darwin" = 0 ]; then
    if [ "$(systemctl is-active "$service" 2>/dev/null || true)" = active ]; then
      echo service
      return 0
    fi
  fi
  if [ -n "$(scan_rebuilds)" ]; then
    echo manual
    return 0
  fi
  echo ""
}

busy_records() { scan_rebuilds; }

# --- run the rebuild ---------------------------------------------------------

print_steps() {
  local steps=""
  [ "$no_pull" = 0 ] && steps="${steps}cd $flake_dir && git pull && "
  if [ "$is_darwin" = 1 ]; then
    steps="${steps}nh darwin switch -H $host"
    [ "$no_clean" = 0 ] && steps="${steps} && mas upgrade && nh clean all --keep-since 4d --keep 3"
  else
    steps="${steps}systemd-inhibit --what=sleep --why='Nix build' nh os switch"
    [ "$no_clean" = 0 ] && steps="${steps} && nh clean all --keep-since 4d --keep 3"
  fi
  printf '%s\n' "$steps"
}

do_rebuild() {
  local rc=0
  cd "$flake_dir" || return 1
  if [ "$no_pull" = 0 ]; then
    git pull || rc=$?
    [ "$rc" = 0 ] || return "$rc"
  fi
  if [ "$is_darwin" = 1 ]; then
    nh darwin switch -H "$host" || rc=$?
  else
    systemd-inhibit --what=sleep --why='Nix build' nh os switch || rc=$?
  fi
  [ "$rc" = 0 ] || return "$rc"
  if [ "$no_clean" = 0 ]; then
    if [ "$is_darwin" = 1 ]; then
      mas upgrade || rc=$?
      [ "$rc" = 0 ] || return "$rc"
    fi
    nh clean all --keep-since 4d --keep 3 || rc=$?
    [ "$rc" = 0 ] || return "$rc"
  fi
  return 0
}

# --- main --------------------------------------------------------------------

# Detection runs before any git pull (also under --force, for reporting,
# unless we are told to skip it entirely via the lock check below).
if [ "$force" = 0 ]; then
  kind="$(report_busy)"
  case "$kind" in
    service)
      if [ "$dry_run" = 1 ]; then
        log "dry-run: $service is active; would follow it and exit without a second rebuild."
        exit 0
      fi
      follow_service
      exit $?
      ;;
    manual)
      records="$(busy_records)"
      if [ "$dry_run" = 1 ]; then
        log "dry-run: another rebuild is running:"
        printf '%s\n' "$records" >&2
        log "would follow it and exit without a second rebuild."
        exit 0
      fi
      follow_manual "$(printf '%s' "$records")"
      exit $?
      ;;
  esac
fi

acquire_lock; lock_rc=$?
if [ "$lock_rc" = 2 ]; then
  err "$lock_error"
  exit 75
fi
if [ "$lock_rc" != 0 ]; then
  # Race: the timer (or a second manual rebuild) took the lock between
  # detection and here.
  if [ "$force" = 1 ]; then
    err "another rebuild holds the lock ($lock_file); not starting (--force does not override the lock)."
    exit 75
  fi
  kind="$(report_busy)"
  case "$kind" in
    service) follow_service; exit $? ;;
    manual)
      records="$(busy_records)"
      follow_manual "$(printf '%s' "$records")"
      exit $?
      ;;
    *)
      # Holder exists (lock is held) but scan can't see it yet — in
      # git-pull/clean phase or behind a wrapper. Poll the lock itself
      # instead of dead-ending at 75.
      wait_for_lock; lock_rc=$?
      if [ "$lock_rc" = 2 ]; then
        exit 75
      fi
      # We own the lock; re-detect before starting our own build so a
      # freshly-visible holder still gets followed instead of doubled.
      release_lock
      kind="$(report_busy)"
      case "$kind" in
        service) follow_service; exit $? ;;
        manual)
          records="$(busy_records)"
          follow_manual "$(printf '%s' "$records")"
          exit $?
          ;;
        "")
          acquire_lock || { err "lock re-taken during handoff; try again."; exit 75; }
          log "no rebuild running. Starting: $(print_steps)"
          do_rebuild
          rc=$?
          [ "$rc" != 0 ] && err "rebuild failed with exit code $rc."
          exit "$rc"
          ;;
      esac
      ;;
  esac
fi

if [ "$dry_run" = 1 ]; then
  log "dry-run: free. Lock acquired and released immediately."
  log "steps: $(print_steps)"
  exit 0
fi

log "no rebuild running. Starting: $(print_steps)"
do_rebuild
rc=$?
if [ "$rc" != 0 ]; then
  err "rebuild failed with exit code $rc."
fi
exit "$rc"
