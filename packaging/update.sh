#!/usr/bin/env bash
# Update a Trace for Linux install made by packaging/install.sh from
# the latest GitHub Release (4rsh14/trace-linux). Self-contained on
# purpose (the small prefix-parsing block is duplicated from
# install.sh). Idempotent; never touches ~/.local/share/TraceDesk
# or any other user data.
set -euo pipefail

REPO="4rsh14/trace-linux"
API_URL="${TRACE_LINUX_API_URL:-https://api.github.com/repos/$REPO/releases/latest}"
ARCH_SUFFIX="linux-x86_64"

PREFIX="/usr/local"
MODE="system"
CHECK=0
TAG=""

usage() {
  cat <<'EOF'
Usage: update.sh [--prefix PREFIX | --user | --system] [--check] [--tag VERSION]

Update a Trace install made by packaging/install.sh from GitHub Releases.

Options:
  --prefix PREFIX   Install is under PREFIX (default: /usr/local)
  --user            Install is per-user under ~/.local
  --system          System-wide install under /usr/local (default)
  --check           Only report whether an update is available
  --tag VERSION     Install VERSION instead of latest (e.g. v1.0.1 or 1.0.1)
  -h, --help        Show this help and exit

Environment:
  TRACE_LINUX_API_URL   Override the GitHub API URL (mainly for testing)

Examples:
  ./packaging/update.sh --check --user
  ./packaging/update.sh --user
  sudo ./packaging/update.sh --tag v1.0.1
EOF
}

strip_v() {
  case "$1" in
    v[0-9]*) printf '%s' "${1#v}" ;;
    *)       printf '%s' "$1" ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      [ $# -ge 2 ] || { printf '%s\n' "update.sh: --prefix needs an argument" >&2; exit 1; }
      PREFIX="$2"
      MODE="prefix"
      shift 2
      ;;
    --user)
      MODE="user"
      shift
      ;;
    --system)
      MODE="system"
      PREFIX="/usr/local"
      shift
      ;;
    --check)
      CHECK=1
      shift
      ;;
    --tag)
      [ $# -ge 2 ] || { printf '%s\n' "update.sh: --tag needs an argument" >&2; exit 1; }
      TAG="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '%s\n' "update.sh: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

case "$MODE" in
  user)   PREFIX="${HOME:?HOME is not set}/.local" ;;
  system) PREFIX="/usr/local" ;;
  prefix) : ;;
esac

BIN_DIR="$PREFIX/bin"
APPS_DIR="$PREFIX/share/applications"
VERSION_FILE="$PREFIX/share/trace-linux/VERSION"

# Currently installed version: the installed binary's --version if it
# answers with a parseable version, else the VERSION file that
# install.sh/update.sh record at install time. Empty if neither exists.
installed_version() {
  if [ -x "$BIN_DIR/trace-linux" ]; then
    local out="" v=""
    # timeout guards against pre-update-flow binaries that would
    # otherwise try to open the GUI on an unknown argument.
    if command -v timeout >/dev/null 2>&1; then
      out="$(timeout 5 "$BIN_DIR/trace-linux" --version 2>/dev/null || true)"
    else
      out="$("$BIN_DIR/trace-linux" --version 2>/dev/null || true)"
    fi
    v="$(printf '%s\n' "$out" | awk 'NR==1 { if ($1 == "trace-linux" && NF >= 2) print $2; else print $NF }')"
    v="$(strip_v "$v")"
    case "$v" in
      [0-9]*.[0-9]*.[0-9]*) printf '%s' "$v"; return 0 ;;
    esac
  fi
  if [ -f "$VERSION_FILE" ]; then
    local recorded=""
    recorded="$(tr -d '[:space:]' < "$VERSION_FILE" || true)"
    recorded="$(strip_v "$recorded")"
    case "$recorded" in
      [0-9]*.[0-9]*.[0-9]*) printf '%s' "$recorded"; return 0 ;;
    esac
  fi
  printf ''
}

# Latest release version (without leading v) from the GitHub API.
# curl + python3 only (no jq). Any failure is a clean error, exit 1,
# before anything on disk is touched.
latest_version() {
  command -v curl >/dev/null 2>&1 || { printf '%s\n' "update.sh: error: curl is required but was not found" >&2; exit 1; }
  command -v python3 >/dev/null 2>&1 || { printf '%s\n' "update.sh: error: python3 is required but was not found" >&2; exit 1; }
  local -a curl_args=(-fsSL)
  case "$API_URL" in
    http://*|https://*) curl_args+=(-H "Accept: application/vnd.github+json") ;;
  esac
  local json=""
  json="$(curl "${curl_args[@]}" "$API_URL" 2>/dev/null)" || {
    printf '%s\n' "update.sh: error: could not query $API_URL (network unavailable, or no GitHub Release published yet)" >&2
    exit 1
  }
  [ -n "$json" ] || { printf '%s\n' "update.sh: error: empty response from $API_URL" >&2; exit 1; }
  local tag=""
  tag="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("tag_name") or "")' 2>/dev/null)" || {
    printf '%s\n' "update.sh: error: could not parse GitHub API response" >&2
    exit 1
  }
  strip_v "$tag"
}

INSTALLED="$(installed_version)"
if [ -n "$TAG" ]; then
  TARGET="$(strip_v "$TAG")"
else
  TARGET="$(latest_version)"
fi
[ -n "$TARGET" ] || { printf '%s\n' "update.sh: error: no target version known (latest-release lookup returned nothing)" >&2; exit 1; }

if [ "$CHECK" -eq 1 ]; then
  if [ -z "$INSTALLED" ]; then
    printf '%s\n' "no recorded version (pre-update-flow install); latest is $TARGET"
  elif [ "$INSTALLED" = "$TARGET" ]; then
    printf '%s\n' "up to date (installed: $INSTALLED)"
  else
    printf '%s\n' "update available: $INSTALLED -> $TARGET"
  fi
  exit 0
fi

if [ -z "$TAG" ] && [ -n "$INSTALLED" ] && [ "$INSTALLED" = "$TARGET" ]; then
  printf '%s\n' "up to date (installed: $INSTALLED) — nothing to do."
  exit 0
fi

printf 'Updating Trace: %s -> %s (prefix: %s)\n' "${INSTALLED:-unknown}" "$TARGET" "$PREFIX"
printf '%s\n' 'update.sh: warning: release checksums/signatures are not verified yet (HTTPS download only).'

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ASSET="trace-linux-$TARGET-$ARCH_SUFFIX.tar.gz"
ASSET_URL="https://github.com/$REPO/releases/download/v$TARGET/$ASSET"
BIN_SRC=""
ICON_SRC=""
DESKTOP_SRC=""

printf 'Downloading %s ...\n' "$ASSET_URL"
if curl -fL --silent --show-error -o "$WORK/$ASSET" "$ASSET_URL" 2>/dev/null; then
  mkdir -p "$WORK/extract"
  tar -xzf "$WORK/$ASSET" -C "$WORK/extract" || { printf '%s\n' "update.sh: error: downloaded asset is not a readable tarball; nothing installed" >&2; exit 1; }
  ROOT=""
  for cand in "$WORK/extract/trace-linux-$TARGET-$ARCH_SUFFIX" "$WORK/extract"; do
    if [ -f "$cand/trace-linux" ]; then ROOT="$cand"; break; fi
  done
  if [ -z "$ROOT" ]; then
    found="$(find "$WORK/extract" -type f -name trace-linux | head -n 1 || true)"
    if [ -n "$found" ]; then ROOT="$(dirname "$found")"; fi
  fi
  [ -n "$ROOT" ] || { printf '%s\n' "update.sh: error: no trace-linux binary inside $ASSET; nothing installed" >&2; exit 1; }
  BIN_SRC="$ROOT/trace-linux"
  for cand in "$ROOT/Trace.png" "$ROOT/trace-linux.png" "$ROOT/assets/Trace.png"; do
    if [ -f "$cand" ]; then ICON_SRC="$cand"; break; fi
  done
  for cand in "$ROOT/trace-linux.desktop" "$ROOT/packaging/trace-linux.desktop"; do
    if [ -f "$cand" ]; then DESKTOP_SRC="$cand"; break; fi
  done
else
  printf '%s\n' "update.sh: no release asset for v$TARGET; falling back to the git-tag source tarball + cargo build..."
  SRC_URL="https://github.com/$REPO/archive/refs/tags/v$TARGET.tar.gz"
  curl -fL --silent --show-error -o "$WORK/src.tar.gz" "$SRC_URL" 2>/dev/null || {
    printf '%s\n' "update.sh: error: could not download $SRC_URL — nothing installed" >&2
    exit 1
  }
  mkdir -p "$WORK/extract"
  tar -xzf "$WORK/src.tar.gz" -C "$WORK/extract" || { printf '%s\n' "update.sh: error: source tarball unreadable; nothing installed" >&2; exit 1; }
  SRCDIR=""
  if [ -d "$WORK/extract/trace-linux-$TARGET" ]; then SRCDIR="$WORK/extract/trace-linux-$TARGET"; fi
  if [ -z "$SRCDIR" ]; then
    SRCDIR="$(find "$WORK/extract" -maxdepth 2 -type d -name "trace-linux-*" | head -n 1 || true)"
  fi
  [ -n "$SRCDIR" ] || { printf '%s\n' "update.sh: error: unexpected source tarball layout; nothing installed" >&2; exit 1; }
  command -v cargo >/dev/null 2>&1 || { printf '%s\n' "update.sh: error: cargo is required for the source build but was not found; nothing installed" >&2; exit 1; }
  printf '%s\n' "Building from source (cargo build --release)..."
  ( cd "$SRCDIR" && cargo build --release ) || { printf '%s\n' "update.sh: error: cargo build failed; nothing installed" >&2; exit 1; }
  BIN_SRC="$SRCDIR/target/release/trace-linux"
  ICON_SRC="$SRCDIR/assets/Trace.png"
  DESKTOP_SRC="$SRCDIR/packaging/trace-linux.desktop"
fi

# Everything below mutates the prefix; validate all inputs first so a
# failed download/build above leaves the existing install untouched.
for f in "$BIN_SRC" "$ICON_SRC" "$DESKTOP_SRC"; do
  if [ -z "$f" ] || [ ! -f "$f" ]; then
    printf '%s\n' "update.sh: error: expected file missing in download: ${f:-<none>}; nothing installed" >&2
    exit 1
  fi
done

install -Dm755 "$BIN_SRC" "$BIN_DIR/trace-linux"
mkdir -p "$BIN_DIR"
ln -sf trace-linux "$BIN_DIR/trace"
install -Dm644 "$ICON_SRC" "$PREFIX/share/pixmaps/trace-linux.png"
if [ "$MODE" = "user" ]; then
  install -Dm644 "$ICON_SRC" "$PREFIX/share/icons/hicolor/256x256/apps/trace-linux.png"
fi
install -Dm644 "$DESKTOP_SRC" "$APPS_DIR/trace-linux.desktop"
mkdir -p "$(dirname "$VERSION_FILE")"
printf '%s\n' "$TARGET" > "$VERSION_FILE"

# Refresh caches when their tools are present (best effort only).
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi
if [ "$MODE" = "user" ] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
fi

cat <<EOF

Updated Trace to $TARGET in $PREFIX:
  $BIN_DIR/trace-linux
  $BIN_DIR/trace -> trace-linux
  $PREFIX/share/pixmaps/trace-linux.png
  $APPS_DIR/trace-linux.desktop
  $VERSION_FILE

Restart the app to pick up the new version. Your saved data
(~/.local/share/TraceDesk) was not touched.
EOF
