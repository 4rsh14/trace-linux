#!/usr/bin/env bash
# Remove exactly what packaging/install.sh installed for the chosen
# prefix mode. Idempotent: missing files are not an error.
set -euo pipefail

PREFIX="/usr/local"
MODE="system"

usage() {
  cat <<'EOF'
Usage: uninstall.sh [--prefix PREFIX] [--user | --system]

Remove a Trace for Linux install made by install.sh.

Options:
  --prefix PREFIX   Remove the install under PREFIX (default: /usr/local)
  --user            Remove the per-user install under ~/.local
  --system          Remove the system-wide install under /usr/local (default)
  -h, --help        Show this help and exit
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      [ $# -ge 2 ] || { printf '%s\n' "uninstall.sh: --prefix needs an argument" >&2; exit 1; }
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
      printf '%s\n' "uninstall.sh: unknown option: $1" >&2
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

# Remove only the files install.sh creates for this mode. `rm -f`
# keeps the script idempotent (safe to run more than once).
rm -f "$PREFIX/bin/trace-linux"
rm -f "$PREFIX/bin/trace"
rm -f "$PREFIX/share/pixmaps/trace-linux.png"
if [ "$MODE" = "user" ]; then
  rm -f "$PREFIX/share/icons/hicolor/256x256/apps/trace-linux.png"
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -q "$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
  fi
fi
rm -f "$PREFIX/share/applications/trace-linux.desktop"
# Version metadata written by install.sh/update.sh.
rm -rf "$PREFIX/share/trace-linux"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$PREFIX/share/applications" >/dev/null 2>&1 || true
fi

echo "Removed Trace from $PREFIX (if it was installed there)."
