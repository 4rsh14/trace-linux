# Trace for Linux

[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platform: Linux](https://img.shields.io/badge/platform-Linux-lightgrey)](#requirements)
[![Language: Rust](https://img.shields.io/badge/language-Rust-orange)](#build--test)
[![Website](https://img.shields.io/badge/website-4rsh14.github.io/trace--linux-blue)](https://4rsh14.github.io/trace-linux/)

A live Linux activity monitor for processes, firewall (nftables) changes,
network connections, DNS queries and file activity — built with Rust.
Ported from [sajjadmrx/Trace](https://github.com/sajjadmrx/Trace) (Windows).

![Trace for Linux network view](docs/assets/linux-network.webp)

Project page: <https://4rsh14.github.io/trace-linux/> · Repo: <https://github.com/4rsh14/trace-linux> · Server edition: <https://4rsh14.github.io/trace-linux-server/>

Select a process to follow its activity, inspect individual events and
replay a saved session. The event log format (JSON Lines) is identical
to the Windows version, so exports replay across platforms.

> **Permissions:** everything works unprivileged in "basic mode"
> (processes, own sockets, own files, transfer counters).
> Run with `scripts/run.sh --root` for full coverage:
> DNS sniffing (AF_PACKET), nftables rule diffing, and other users'
> processes' sockets/files — the Linux equivalent of the original's
> administrator elevation. Prefer `run.sh --root` over bare `sudo`:
> sudo scrubs `WAYLAND_DISPLAY`/`DISPLAY`, so the window can't open
> (display env is preserved by run.sh — see Requirements).

## How the original works

The Windows app (`trace-desk`, Rust + egui) runs three background threads
feeding one UI over `mpsc` channels:

1. **Polling thread (750 ms)** — snapshots processes via ToolHelp and
   established TCP sockets via `GetExtendedTcpTable`, then diffs
   successive snapshots to emit `Started` / `Exited` / `Child started`
   and `TCP active/opened/ended` events.
2. **ETW trace session (`ferrisetw`)** — enables DNS Client, Network,
   Registry and FileIO providers. Streams DNS results, TCP/UDP
   connect/accept and byte-transfer totals for all processes, plus
   file/registry operations filtered to the *selected* PID (tracked in
   an atomic). Transfers are accumulated per-flow and drained by the UI
   once per second.
3. **Firewall thread** — subscribes to the Windows Firewall operational
   event channel, preloads the last 120 records, then streams live
   rule/profile changes with tray-balloon alerts (2,000 firewall events
   retained; 20,000 other events for the process/network/file views).

The egui desk shows a process sidebar with 24-second sparklines (events
per second), an animated activity graph (process → destinations), an
event table, JSONL export to `%LOCALAPPDATA%\TraceDesk`, replay with a
scrub slider, drag-and-drop log loading, and a **Requests** inspector
that reads HAR archives or a followed JSONL HTTP log (with secret
masking) — the only fully portable module.

## Linux equivalents

| Windows | Linux (this port) |
|---|---|
| ToolHelp process snapshot | `/proc/<pid>/stat` scan |
| `GetExtendedTcpTable` (established TCP, owner PID) | `/proc/net/{tcp,tcp6}` + inode→PID via `/proc/*/fd` symlinks |
| ETW DNS provider (event 3008) | AF_PACKET sniffing of UDP/53, correlated query↔response |
| ETW Network provider byte totals | `ss -tinp` `bytes_sent`/`bytes_received` deltas for the selected PID |
| ETW FileIO/Registry (selected PID) | inotify watches on the selected process's open files' directories (Registry has no Linux analogue; config files surface as file writes) |
| Windows Firewall event channel | `nft -j list ruleset` snapshot diffing (handle appeared → Rule added, vanished → deleted, changed → modified), 2 s cadence, retry loop |
| Tray balloon (`Shell_NotifyIcon`) | `notify-send` desktop notifications |
| `GetOpenFileNameW` dialog | `zenity --file-selection` |
| `explorer.exe` | `xdg-open` |
| `%LOCALAPPDATA%\TraceDesk` | `$XDG_DATA_HOME/TraceDesk` (default `~/.local/share/TraceDesk`) |
| Segoe UI font | DejaVu Sans when present |
| SHGetFileInfo process icons | first-letter avatar (no per-app icon lookup) |
| UAC administrator manifest | run with `sudo` for privileged features |
| MSI/EXE packaging | distro packages / single binary (see Packaging) |

## Install as an app

```sh
./packaging/install.sh          # system-wide to /usr/local (trace + desktop menu)
./packaging/install.sh --user   # per-user to ~/.local
trace                           # run it (or find "Trace" in your desktop menu)
./packaging/uninstall.sh        # remove (--user / --prefix to match the install)
```

For full mode after installing, see the Permissions note above
(`scripts/run.sh --root` from a checkout).

### Updating

* AUR users update automatically: `yay -S trace-linux` (or your AUR helper).
* install.sh installs: `./packaging/update.sh` (`--check` only reports).
* Source checkouts: `git pull && ./scripts/run.sh`.

## Get started

```sh
cargo build --release
./target/release/trace-linux          # basic mode
scripts/run.sh --root                 # full mode (DNS + nftables)
```

It starts in the Firewall view. Leave it open or minimized for
monitoring; closing it ends capture. It installs no service and changes
no firewall rules.

## Requirements

Build: a Rust toolchain (edition 2024) and Cargo.

Runtime — for a Wayland **or** Xorg desktop session (the GUI toolkit,
egui/winit, is built with both backends; `scripts/run.sh` warns if
neither `WAYLAND_DISPLAY` nor `DISPLAY` is set). Clipboard **Copy**
buttons work on both. Under `sudo`, use `scripts/run.sh --root`:
bare `sudo` drops the display environment and the window won't open.

Optional tools — a missing one only disables its feature; basic mode
still runs (`run.sh` warns about missing ones at launch):

| Tool | Provides | Package (example names) |
|---|---|---|
| `nft` | nftables firewall view (needs root/`CAP_NET_ADMIN` to read the ruleset) | `nftables` |
| `ss` | per-process transfer counters (selected process) | `iproute2` (Arch/Debian), `iproute` (Fedora) |
| `notify-send` | desktop alerts (libnotify) | `libnotify` (Arch/Fedora), `libnotify-bin` (Debian/Ubuntu) |
| `zenity` | file pickers (Replay, Open HAR, Follow HTTP log) | `zenity` |
| `xdg-open` | "Open exports" folder button | `xdg-utils` |
| `nvidia-smi` | NVIDIA GPU panel (util/VRAM/temp/processes) | your GPU driver |
| _(sysfs)_ | AMD/Intel GPU panel via `/sys/class/drm/card*/device` + optional `rocm-smi` | kernel driver only |

Plus a usable font: DejaVu Sans is used when found at a known system
path, otherwise egui's bundled default fonts (basic text renders;
some scripts/emoji may not). Proper font discovery is a known TODO.

Install examples (package names vary by distro):

```sh
# Arch
sudo pacman -S nftables iproute2 libnotify zenity xdg-utils ttf-dejavu
# Debian/Ubuntu
sudo apt install nftables iproute2 libnotify-bin zenity xdg-utils fonts-dejavu-core
# Fedora
sudo dnf install nftables iproute libnotify zenity xdg-utils dejavu-sans-fonts
```

Note on `zenity`: there is currently **no fallback picker** — without
it, picker buttons do nothing. Drag-and-drop a `.jsonl` file onto the
window still works for Replay.

Full mode runs as root, so exports land under root's data dir
(`~/.local/share/TraceDesk`); basic mode uses your own.

## System tab (Task Manager / btop style)

Click **System** in the top bar for a live resource overview, sampled
every second from `/proc` + `statvfs` (no root needed):

* **CPU** — overall usage bar, per-core bars, 1/5/15-minute load average.
* **RAM** — used/total (cache counted free, like `free`), swap when present.
* **Disk** — per-filesystem used/total bars for `/` and `$HOME`, plus
  whole-disk read/write throughput from `/proc/diskstats`.
* **GPU** — vendor card (NVIDIA via `nvidia-smi`, AMD/Intel via
  `/sys/class/drm` sysfs, ROCm fallback): util %, VRAM used/total, temp.
  Hybrid laptops show the first matching card per vendor.
* **Processes** — table (PID, name, %CPU single-core scale, RSS, state)
  split into scopes, with filter chips: **User** (your session apps),
  **System** (root daemons/services), **Kernel** (kworkers etc.).
  Classification uses the `PF_KTHREAD` flag, bracketed comm, and
  effective uid. Sorting is by %CPU; type in the sidebar search to
  filter by name/PID. Clicking a row selects that process and jumps
  to the Activity tab to follow its events.

## Investigate a change

* Click **Firewall live** for the global nftables feed. Select
  **Rules only** to focus on rule operations.
* Click a row for table/chain/handle, match expressions and verdict.
  Note: Linux has no "modifying application" field — the entry shows
  `nftables` as the actor. A recorded change does not establish
  malicious intent.
* Firewall alerts are enabled at launch; **Test alert** sends a sample
  through libnotify. Startup listings are logged without desktop alerts.

## Explore activity

* Click **All processes** or choose a process on the left. The lines
  show up to five recent distinct destinations; sparklines count
  observed events per second for 24 seconds.
* Sampling runs every 750 ms; short-lived activity can be missed.
  A TCP endpoint alone does not identify a domain or direction.
* DNS answers are independent observations. Apps using DoH/DoT bypass
  UDP/53 sniffing. No HTTPS decryption or request body capture from
  kernel events. Selecting a process enables its file watching and
  transfer counters. Use **Pause view** to inspect a snapshot —
  monitoring and alerts continue.

## Inspect requests

* **Open HAR** loads a browser/application HTTP archive (≤ 32 MiB,
  5,000 entries). Try `examples/sample.har`.
* **Follow HTTP log** reads a growing UTF-8 JSONL file — one HAR entry
  per line (`examples/requests.jsonl`). Live logs keep a rolling
  history (40 MiB / 5,000 entries); reopen after rotation.
* Click a request to compare sent/received data: formatted JSON, UTF-8
  text, headers, form fields, hex. Common secret fields are masked.
  Imported bodies are excluded from Trace event exports.

## Save history

The app retains 2,000 firewall events plus 20,000 other events in
memory. **Export** saves the filtered view as JSON Lines under
`~/.local/share/TraceDesk`. **Replay** (or drag-and-drop a `.jsonl`
file) scrubs through saved events; **Resume** returns to live data.
Export files may contain sensitive paths, domains, addresses and
usernames — they stay local until you move or share them.

## Build & test

```sh
cargo build --release     # binary: target/release/trace-linux (12 MB)
cargo test                # 58 unit tests (parsers, counters, DNS, roundtrip)
```

Requires a Rust toolchain (edition 2024). Runtime tools (nft, ss,
notify-send, zenity, xdg-open): see Requirements above.

## Packaging

An Arch package recipe lives in [`aur/PKGBUILD`](aur/PKGBUILD)
(pkgver 1.0.0, matching the `v1.0.0` tag). AUR submission is pending
the Arch incident — build from source meanwhile (see Get started).

TODO: no `.deb` build script yet (`scripts/build-deb.sh` does not exist) — package the release binary
plus a `.desktop` entry (`packaging/trace-linux.desktop`) with your
distro tooling, or simply distribute the binary and run it with
`scripts/run.sh --root` for full mode. Note the binary is dynamically
linked against system libc/libm/libgcc_s (not fully static) — build
on the oldest distro you target; libnotify is invoked as a subprocess
(`notify-send`), not linked. Package names for the runtime tools are
in Requirements above.

## Related projects & sites

- **This project's site:** [4rsh14.github.io/trace-linux](https://4rsh14.github.io/trace-linux/)
- **Server edition (headless)** — web dashboard + TUI, no GUI, for servers/SSH/systemd:
  [repo](https://github.com/4rsh14/trace-linux-server) ·
  [site](https://4rsh14.github.io/trace-linux-server/)
- **macOS sibling** — same UI and JSONL format on macOS:
  [repo](https://github.com/4rsh14/trace-mac) ·
  [site](https://4rsh14.github.io/trace-mac/)
- **Main page:** [4rsh14.github.io](https://4rsh14.github.io/)

## Upstream

Original project: <https://github.com/sajjadmrx/Trace>
Released under the MIT License (see LICENSE and UPSTREAM.md). Based on sajjadmrx/Trace by sajjadmrx — upstream code remains © its authors; see LICENSE for details.

## License

MIT — see [LICENSE](LICENSE). This project is a port of
[sajjadmrx/Trace](https://github.com/sajjadmrx/Trace); upstream attribution
and license details are in [UPSTREAM.md](UPSTREAM.md).
