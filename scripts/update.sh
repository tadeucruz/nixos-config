#!/usr/bin/env bash
# Bump all the pinned upstream dependencies in one shot:
#
#   ogc      OpenGamingCollective kernel modules/ogc-kernel.nix
#   nexus    Nexus Launcher  modules/nexus-launcher.nix
#   flake    nix flake lock  flake.lock
#
# Used manually and by .github/workflows/check-updates.yml (single pipeline
# that opens one PR with every bump).
#
# Note: proton-ge and proton-cachyos are now provided by nixpkgs via
#       pkgs.proton-ge-bin and pkgs.proton-cachyos-bin
#       They are updated automatically through nixpkgs updates.
#
# Exit codes: 0 = success (nothing to do / applied), 1 = error. Results are
# communicated on stdout: check prints "pending:<tools>", apply prints the
# markdown summary (empty when nothing applied).
#
#   ./scripts/update.sh check                    # aggregate: prints pending, exit 0
#   ./scripts/update.sh apply                    # aggregate: prints summary, exit 0
#   ./scripts/update.sh <tool> --check
#   ./scripts/update.sh <tool> --apply [tag]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS=(flake ogc nexus)
# Tools with pending updates, printed on stdout so the workflow can use them
# in the PR body. Human messages go to stderr.
PENDING=""
APPLIED=""
# Markdown lines (one per applied tool) for the PR body, printed on stdout by
# apply_all.
SUMMARY_LINES=()

die() {
  echo "error: $*" >&2
  exit 1
}

tool_file() {
  case "$1" in
    ogc) echo "$ROOT/modules/ogc-kernel.nix" ;;
    nexus) echo "$ROOT/modules/nexus-launcher.nix" ;;
    flake) echo "$ROOT/flake.lock" ;;
    *) die "unknown tool: $1 (expected ${TOOLS[*]})" ;;
  esac
}

tool_repo() {
  case "$1" in
    ogc) echo "OpenGamingCollective/linux" ;;
    nexus) echo "domsvoboda/nexus-launcher" ;;
    flake) die "flake has no upstream repo" ;;
    *) die "unknown tool: $1" ;;
  esac
}

tool_label() {
  case "$1" in
    ogc) echo "OGC kernel" ;;
    nexus) echo "Nexus Launcher" ;;
    flake) echo "flake.lock" ;;
  esac
}

current_release() {
  case "$1" in
    ogc) sed -n 's/^  ogcRelease = "\(.*\)";$/\1/p' "$(tool_file "$1")" ;;
    nexus) sed -n 's/^[[:space:]]*release = "\(.*\)";$/\1/p' "$(tool_file "$1")" ;;
    flake) die "flake.lock has no pinned release" ;;
  esac
}

# /releases/latest answers with the most recently published release, which for
# OGC is usually the LTS branch (v6.18.60-lts-ogc1) — a downgrade from 7.x.
latest_tag_ogc() {
  local tag
  # `~rc` sorts below the final release of the same base (sort -V semantics),
  # mirroring the old python key; the ~ is stripped from the result.
  tag="$(git ls-remote --tags --refs "https://github.com/$(tool_repo ogc)" \
    | sed -n 's#.*refs/tags/\(v[0-9][^ ]*-ogc[0-9][0-9]*\)$#\1#p' \
    | grep -v -- -lts- \
    | sed 's/-rc/~rc/' | sort -V | tail -1 | sed 's/~rc/-rc/')" || die "could not list OGC tags"
  [[ -n "$tag" ]] || die "could not resolve the latest non-LTS OGC tag"
  echo "$tag"
}

# Resolve the web redirect instead of hitting api.github.com — unauthenticated
# API calls get rate-limited (HTTP 403) on CI runners, which previously made
# the proton pipeline collapse into garbage URLs ("" <tag> "").
# Follow the whole chain: a renamed repo redirects to its new name first and
# only then to the release tag, so looking at a single hop is not enough.
latest_tag() {
  local url tag
  if [[ "$1" == ogc ]]; then
    latest_tag_ogc
    return
  fi
  url="$(curl -fsSL --http1.1 -o /dev/null -w '%{url_effective}' \
    "https://github.com/$(tool_repo "$1")/releases/latest")" || die "could not resolve latest release"
  tag="${url##*/}"
  [[ "$url" == */releases/tag/* && -n "$tag" ]] || die "unexpected latest-release redirect: $url"
  echo "$tag"
}

version_of_tag() {
  local tool="$1" tag="$2"
  case "$tool" in
    ogc) echo "$tag" ;;
    nexus)
      [[ "$tag" == native-v* ]] && echo "${tag#native-v}" || die "unexpected nexus tag: $tag"
      ;;
    flake) die "flake has no tags" ;;
  esac
}

asset_url() {
  local tool="$1" version="$2" tag="$3"
  case "$tool" in
    ogc) echo "https://github.com/$(tool_repo "$tool")/archive/refs/tags/${tag}.tar.gz" ;;
    nexus) echo "https://github.com/$(tool_repo "$tool")/releases/download/${tag}/Nexus-x86_64.AppImage" ;;
    flake) die "flake has no assets" ;;
  esac
}

# Pure file hash (fetchurl), version-independent across nix versions.
sri() {
  nix hash convert --hash-algo sha256 --to sri "$1"
}

rewrite_pin() {
  local tool="$1" release="$2" hash="$3" file key tmp
  file="$(tool_file "$tool")"
  key=ogcRelease
  [[ "$tool" == ogc ]] || key=release
  # temp file + mv instead of `sed -i`: BSD and GNU sed disagree on -i syntax.
  tmp="${file}.tmp"
  sed -e "s|$key = \"[^\"]*\";|$key = \"$release\";|" \
    -e "s|hash = \"sha256-[^\"]*\";|hash = \"$hash\";|" "$file" >"$tmp" && mv "$tmp" "$file"
}

check_tool() {
  local tool="$1" current latest
  current="$(current_release "$tool")"
  latest="$(latest_tag "$tool")"
  if [[ "$(version_of_tag "$tool" "$latest")" == "$current" ]]; then
    echo "$(tool_label "$tool") up to date (${current})" >&2
    return 0
  fi
  echo "$(tool_label "$tool") update available: ${current} -> $(version_of_tag "$tool" "$latest")" >&2
  PENDING="$PENDING $tool"
}

check_flake() {
  local keep="${1:-}"
  echo "checking flake.lock..." >&2
  # `nix flake update` is the only reliable way to know; it mutates the lock.
  # With --keep the change is left in place so later checks see the newer
  # nixpkgs; check_all reverts it at the end.
  nix flake update --flake "$ROOT" >&2
  if git -C "$ROOT" diff --quiet -- flake.lock; then
    echo "flake.lock up to date" >&2
    [[ "$keep" == --keep ]] || git -C "$ROOT" checkout -- flake.lock
    return 0
  fi
  echo "flake.lock update available" >&2
  PENDING="$PENDING flake"
  [[ "$keep" == --keep ]] || git -C "$ROOT" checkout -- flake.lock
}

apply_tool() {
  local tool="$1" tag="${2:-$(latest_tag "$1")}" current release hash path url
  [[ -n "$tag" ]] || die "empty tag; won't build a download URL from it"
  current="$(current_release "$tool")"
  release="$(version_of_tag "$tool" "$tag")"
  [[ "$release" != "$current" ]] || { echo "$(tool_label "$tool") already at ${release}" >&2; return 0; }

  echo "updating $(tool_label "$tool") ${current} -> ${release}" >&2
  url="$(asset_url "$tool" "$release" "$tag")"
  echo "fetching hash ($url)..." >&2
  # Without this the empty output flows into sri and surfaces as an unrelated
  # "hash '' has wrong length" error when an upstream asset gets renamed.
  path="$(nix-prefetch-url "$url")" || die "could not fetch $url"
  hash="$(sri "$path")"
  rewrite_pin "$tool" "$release" "$hash"
  echo "$(tool_label "$tool") pinned to ${release}" >&2
  APPLIED="$APPLIED $tool"

  SUMMARY_LINES+=("- **$(tool_label "$tool")**: \`${current}\` → \`${release}\`")
}

apply_flake() {
  echo "updating flake.lock..." >&2
  nix flake update --flake "$ROOT" >&2
  if git -C "$ROOT" diff --quiet -- flake.lock; then
    echo "flake.lock up to date" >&2
    return 0
  fi
  echo "flake.lock updated" >&2
  APPLIED="$APPLIED flake"
  SUMMARY_LINES+=("- **flake.lock**: updated via \`nix flake update\`")
}

# Aggregate check: prints "pending:<tools>" on stdout (empty when nothing is
# pending) and exits 0. Errors abort.
check_all() {
  for tool in "${TOOLS[@]}"; do
    if [[ "$tool" == flake ]]; then
      # Keep the lock update so later tools see the newer nixpkgs; revert it
      # after all checks.
      check_flake --keep
    else
      check_tool "$tool"
    fi
  done
  git -C "$ROOT" checkout -- flake.lock 2>/dev/null || true
  echo "pending:${PENDING}"
}

# Aggregate apply: exits 0 whether or not anything was applied. Errors abort.
# The markdown summary (PR body) goes to stdout; human messages to stderr.
apply_all() {
  for tool in "${TOOLS[@]}"; do
    if [[ "$tool" == flake ]]; then
      apply_flake
    else
      apply_tool "$tool"
    fi
  done
  echo "applied:${APPLIED}" >&2
  for line in "${SUMMARY_LINES[@]}"; do
    echo "$line"
  done
}

usage() {
  die "usage: $0 check | apply | <ogc|nexus|flake> --check | --apply [tag]"
}

case "${1:-}" in
  check) check_all ;;
  apply) apply_all ;;
  ogc|nexus|flake)
    tool="$1"
    shift
    case "${1:-}" in
      --check)
        if [[ "$tool" == flake ]]; then
          check_flake
        else
          check_tool "$tool"
        fi
        ;;
      --apply)
        if [[ "$tool" == flake ]]; then
          apply_flake
        else
          apply_tool "$tool" "${2:-}"
        fi
        ;;
      *) usage ;;
    esac
    ;;
  *) usage ;;
esac