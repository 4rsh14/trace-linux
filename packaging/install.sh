#!/usr/bin/env bash
# Install Trace for Linux as a desktop application: the trace-linux
# binary, a `trace` command on PATH, the icon, and a desktop-menu
# entry. This does not change scripts/run.sh or the app itself.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
PREFIX="/usr/local"
MODE="system"

usage() {
  cat <<'EOF'
Usage: install.sh [--prefix PREFIX] [--user | --system]

Install Trace for Linux (binary + `trace` command + desktop entry).

Options:
  --prefix PREFIX   Install under PREFIX (default: /usr/local)
  --user            Install per-user under ~/.local
  --system          System-wide install under /usr/local (default)
  -h, --help        Show this help and exit

Examples:
  sudo ./packaging/install.sh            # system-wide, /usr/local
  ./packaging/install.sh --user          # per-user, ~/.local
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      [ $# -ge 2 ] || { printf '%s\n' "install.sh: --prefix needs an argument" >&2; exit 1; }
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
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '%s\n' "install.sh: unknown option: $1" >&2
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

# Build the release binary if needed (same check as scripts/run.sh).
cd "$REPO_ROOT"
if [ ! -x target/release/trace-linux ]; then
  echo "install.sh: release binary not found, building (cargo build --release)..." >&2
  cargo build --release
fi

# Optional runtime tools (see README.md "Requirements"). A missing
# one only disables its feature; basic mode still runs.
missing=""
for tool in nft ss zenity notify-send; do
  command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
  printf '%s\n' \
    "install.sh: warning: optional tools not found:$missing" \
    'Features needing them degrade; basic mode still runs. See README.md Requirements.' >&2
fi

# Install the binary, the `trace` alias, the icon(s) and the desktop entry.
install -Dm755 target/release/trace-linux "$BIN_DIR/trace-linux"
mkdir -p "$BIN_DIR"
ln -sf trace-linux "$BIN_DIR/trace"
install -Dm644 assets/Trace.png "$PREFIX/share/pixmaps/trace-linux.png"
if [ "$MODE" = "user" ]; then
  install -Dm644 assets/Trace.png "$PREFIX/share/icons/hicolor/256x256/apps/trace-linux.png"
fi
install -Dm644 packaging/trace-linux.desktop "$APPS_DIR/trace-linux.desktop"

# Record the installed version so packaging/update.sh can tell what is
# currently installed (falls back to "unknown" if Cargo.toml has none).
INSTALLED_VERSION="$(sed -n 's/^version = "\([^"]*\)".*/\1/p' Cargo.toml | head -n 1)"
[ -n "$INSTALLED_VERSION" ] || INSTALLED_VERSION="unknown"
mkdir -p "$PREFIX/share/trace-linux"
printf '%s\n' "$INSTALLED_VERSION" > "$PREFIX/share/trace-linux/VERSION"

# Refresh caches when their tools are present (best effort only).
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi
if [ "$MODE" = "user" ] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
fi

# Warn if the install bin dir is not on PATH, so `trace` won't resolve.
case ":${PATH:-}:" in
  *":$BIN_DIR:"*) ;;
  *)
    printf '%s\n' \
      "install.sh: warning: $BIN_DIR is not on your PATH." \
      "Add it (e.g. export PATH=\"$BIN_DIR:\$PATH\") or run the full path: $BIN_DIR/trace" >&2
    ;;
esac

cat <<EOF

Installed Trace to $PREFIX:
  $BIN_DIR/trace-linux
  $BIN_DIR/trace -> trace-linux
  $PREFIX/share/pixmaps/trace-linux.png
  $APPS_DIR/trace-linux.desktop
  $PREFIX/share/trace-linux/VERSION

Next steps:
  Run \`trace\` to launch (or use the desktop-menu entry "Trace").
  Full mode (DNS sniffing, nftables diffing): scripts/run.sh --root from a checkout,
  or sudo trace-linux (display env may need preserving — see README).
  Uninstall: ./packaging/uninstall.sh (add --user if you installed with --user).
EOF
