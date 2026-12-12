#!/bin/sh
# Launch Trace for Linux. Pass --root for full mode (DNS sniffing,
# nftables diffing, other users' processes).
#
# Full mode prompts for sudo *inside the app* (see src/ui.rs
# `sudo_prompt`) instead of in this terminal — but sudo still needs
# your display environment to open the window. Wayland/X11 sessions
# export WAYLAND_DISPLAY / DISPLAY / XDG_RUNTIME_DIR / XAUTHORITY;
# a bare `sudo` scrubs them ("Authorization required, but no
# authorization protocol specified"), so we preserve exactly those,
# plus DBUS_SESSION_BUS_ADDRESS (notify-send / zenity talk to the
# session bus) and XDG_SESSION_TYPE (some toolkits pick a display
# backend from it; harmless on plain X11).
#
# HOME / XDG_DATA_HOME are deliberately NOT preserved: under sudo
# they stay root's, so exports land in root's data dir instead of
# scattering root-owned files through your home.
cd "$(dirname "$0")/.." || exit 1
if [ ! -x target/release/trace-linux ]; then
  cargo build --release || exit 1
fi

# Preflight: without a display the GUI cannot open. Warn (but still
# try) — a few setups discover a default Wayland socket even when
# WAYLAND_DISPLAY is unset.
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
  printf '%s\n' \
    'trace-linux: neither DISPLAY nor WAYLAND_DISPLAY is set.' \
    'Start it from a graphical Wayland or Xorg session (or forward X11 over SSH with ssh -X).' >&2
fi

# Optional runtime tools (see README.md "Requirements"). A missing
# one only disables its feature; basic mode still runs.
missing=""
for tool in nft ss notify-send zenity xdg-open; do
  command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
done
if [ -n "$missing" ]; then
  printf '%s\n' \
    "trace-linux: optional tools not found:$missing" \
    'Basic mode still runs; features needing them degrade. See README.md Requirements.' >&2
fi

if [ "${1:-}" = "--root" ]; then
  exec sudo --preserve-env=WAYLAND_DISPLAY,DISPLAY,XDG_RUNTIME_DIR,XAUTHORITY,DBUS_SESSION_BUS_ADDRESS,XDG_SESSION_TYPE \
    ./target/release/trace-linux
else
  exec ./target/release/trace-linux
fi
