<div align="center">

# ReyPanel

### Free, open-source Dynamic Island & Control Center for Linux/Wayland

*Works alongside your existing Waybar, Ashell, Ironbar, KDE Plasma, or GNOME bar — never replaces your desktop shell.*

[![License: MIT](https://img.shields.io/badge/License-MIT-19e3eb.svg?style=flat-square)](LICENSE)
[![Wayland](https://img.shields.io/badge/Wayland-Hyprland%20%7C%20KDE%206%20%7C%20Sway%20%7C%20Niri%20%7C%20GNOME%20%7C%20COSMIC-0a84ff?style=flat-square)](#compositor-compatibility)
[![Languages](https://img.shields.io/badge/i18n-11%20Languages-30d158?style=flat-square)](#why-reypanel)
[![Stack](https://img.shields.io/badge/Built%20with-C%2B%2B%20%2F%20Qt6%20%2F%20Python-ff9f0a?style=flat-square)](#architecture)
[![Privacy](https://img.shields.io/badge/Privacy-Offline--First%20%C2%B7%20Zero%20Telemetry-bf5af2?style=flat-square)](#why-reypanel)

<br />

<img src="docs/screenshots/media-ldac.png" alt="ReyPanel Media Tab — LDAC 990k, 96 kHz, ReySeekBar & Synced Lyrics" width="880" />

<table>
  <tr>
    <td><img src="docs/screenshots/controls-hdr.png" alt="ReyPanel Control Center — One-Click HDR/SDR, Brightness Presets & Quick Toggles" /></td>
    <td><img src="docs/screenshots/activity-monitor.png" alt="ReyPanel Activity Monitor — dGPU Sleeping (0W) Battery Protection & Live Sparklines" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Control Center</b> — One-Click HDR/SDR, SDR nits &amp; Quick Toggles</sub></td>
    <td align="center"><sub><b>Activity Monitor</b> — dGPU D3cold (0W) Protection &amp; Live Metrics</sub></td>
  </tr>
</table>

> **Try it safely with zero network traffic:** Run `reypanel --demo` to launch ReyPanel in fully anonymized Demo Mode — ideal for testing, screenshots, and screen recordings.

</div>

---

## Why ReyPanel?

ReyPanel brings a fluid, native Dynamic Island and 14-module Control Center to Linux without asking you to abandon your bar, sacrifice battery life, or compromise on privacy.

- **Audiophile PipeWire & Bluetooth LDAC / 96 kHz Control** — Dynamically detects your headset's real available A2DP codecs (`SBC`, `SBC-XQ`, `AAC`, `aptX`, `aptX-HD`, `LDAC`), manages WirePlumber LDAC bitrate quality (`Auto` / `660k SQ` / `990k HQ`), and switches PipeWire sample rates (`Auto`, `44.1`, `48`, `96 kHz`) without ever resetting your active codec.
- **One-Click HDR / SDR & Multi-Monitor Brightness** — Native HDR/SDR toggling with SDR nits control, multi-monitor switching, `25% / 50% / 75% / 100%` presets, and external monitor brightness via `ddcutil`.
- **Hybrid Laptop dGPU D3cold Battery Protection** — Renders on Qt6's CPU raster scenegraph (no Mesa/NVIDIA EGL wake) and inspects `/sys/bus/pci/devices/*/power/runtime_status` before calling `nvidia-smi`, keeping sleeping discrete GPUs at `0W`.
- **~72 MB Lightweight Footprint** — Thin C++/Qt6 Wayland host paired with a single async Python `dbus-fast` daemon, lazy QML tab unloading when hidden, and periodic glibc `malloc_trim` heap reclamation.
- **Zero Telemetry & Strict Offline-First Privacy** — Makes zero outbound network requests on a default install. Weather, IP geolocation, lyrics, translation, AI shortcuts, and LAN Beam are strictly **opt-in**.
- **Secret-Safe Clipboard & Micro-Dev Utilities** — Automatically discards password manager entries (`KeePassXC`, `Bitwarden`, `1Password`, `x-kde-passwordManagerHint`), includes a 1-click Pause button for screen sharing, auto-detects Hex/RGB color swatches, and decodes `JWT`, `Base64`, `Unix` timestamps, and `JSON` offline.
- **11-Language Live Localization** — Auto-detects your system locale and ships built-in Qt Linguist catalogs for `en`, `tr`, `de`, `fr`, `es`, `pt`, `it`, `ru`, `ja`, `ko`, and `zh` with instant hot-switching in Settings (no restart required).
- **Notification-Safe** — `org.freedesktop.Notifications` daemon mode is opt-in (`act_as_daemon = false`) with conflict detection so ReyPanel never hijacks Dunst, Mako, SwayNC, KDE Plasma, or GNOME notifications.

---

## Dynamic Island & Live Activities

| Live Activity / Feature | What It Does |
| :--- | :--- |
| **Adaptive Notch Pill & HUDs** | Top-center Dynamic Island with fullscreen auto-hide, thin-line/dodge behavior over maximized windows, top-edge recall, optional idle pill (`--pill`), and `<20 ms` volume & brightness HUDs. |
| **Privacy Monitor & Call Capsule** | Live process-aware microphone (PipeWire) and webcam (`/dev/video*`) privacy dots showing the active app; turns into a compact call capsule with 1-click mic mute during Discord, Zoom, or Meet calls. |
| **Hardware Live Cards (PortPop & BT)** | Animated plug-in cards showing negotiated USB-C PD / AC wattage & battery %, Bluetooth headset battery & active codec (`LDAC` / `SBC-XQ`), and battery-only cards for mice & keyboards (plus low-battery alerts). |
| **Builds, CLI Agents & Live Activity API** | Automatically tracks long-running builds (`cmake`, `cargo`, `ninja`, `make`, `docker`, `nix`) and CLI coding agents (`claude`, `codex`, `aider`, `opencode`, `cursor-agent`) with completion alerts — plus a CLI & D-Bus API for custom scripts. |
| **Next Event & 20-20-20 Eye Break** | Displays a live countdown chip for your next upcoming reminder in the pill, and offers an opt-in, call-aware 20-20-20 eye-break ring (`eye_break_enabled = false` by default). |
| **Under-Camera Studio** | 1-click **Quick Webcam Mirror** and **Mini Teleprompter** (Mirror / Prompter / Split modes) positioned directly beneath your laptop lens, synced with your Notes tab. |
| **3-Zone Quick Drop & LAN Beam** | Drag files to the top edge to park them in the File Shelf, convert formats, or transfer wirelessly over local Wi-Fi via opt-in **LocalSend / QR LAN Beam** without any cloud. |

---

## 14-Module Control Center

| # | Module | Highlights |
| :-: | :--- | :--- |
| 1 | **Media** | Multi-source MPRIS2 player switcher, album-art accent adaptation, original 3-style **ReySeekBar** (`vernier`, `neon`, `glass`), synced lyrics + opt-in system-language translation, dynamic Bluetooth codec & LDAC quality switcher, and `44.1 / 48 / 96 kHz` PipeWire selector. |
| 2 | **Control Center** | Multi-monitor switcher, brightness presets + `ddcutil`, 1-click **HDR/SDR** & SDR nits, Night Shift, power profiles (`power-profiles-daemon` / `tuned-ppd`), Wi-Fi (D-Bus, QR share, Hotspot), Bluetooth manager, per-app audio mixer, Caffeine, Airplane, DND, and battery health/cycles. |
| 3 | **File Shelf** | Hold dragged files, quick file preview, instant format conversion (`WebP`, `PNG`, `JPG`, `PDF`), and opt-in **LocalSend / Wi-Fi QR LAN Beam** send & phone-to-shelf receive. |
| 4 | **Tools** | XDG Portal / `grim+slurp` screenshots, quick file converter, **Mirror / Teleprompter**, **KeyWipe** (30s exclusive Wayland keyboard cleaning lock), **Screen Eyedropper** (`PickColor` / `hyprpicker`), instant Eye Break, and recent captures. |
| 5 | **Clipboard** | Secret-safe clipboard history, screen-share Pause toggle, pinning, opt-in translation, auto **Hex/RGB color swatch**, and offline **Devly** decoder (`JWT`, `Base64`, `Unix`, `JSON`). |
| 6 | **Activity Monitor** | Live CPU, RAM, GPU, NPU, Disk, and Network sparklines, process termination, and RTD3 D3cold hybrid dGPU sleep protection. |
| 7 | **Quick Search** | Fast launcher for desktop apps, files, built-in calculator, and quick actions. |
| 8 | **Calendar** | Reminders with natural-language EN/TR parser and live Dynamic Island alert banners. |
| 9 | **Tasks** | Lightweight to-do manager with due-date tracking. |
| 10 | **Notes** | Local scratchpad with direct handoff to the under-camera Mini Teleprompter. |
| 11 | **Widgets** | Disk usage meters, opt-in Open-Meteo weather with saved cities, and quick countdown timer. |
| 12 | **AI Hub** | Configurable shortcuts for your preferred web/local AI workspaces. |
| 13 | **Screen Time** | 100% local daily & weekly application usage tracking. |
| 14 | **Notifications** | Conflict-safe, opt-in `org.freedesktop.Notifications` history center. |

---

## Compositor Compatibility

| Compositor | Layer Placement | Background Blur | One-Click HDR / SDR | Night Shift | Clipboard History | Region Screenshot |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Hyprland** | `wlr-layer-shell-v1` | `ext-background-effect-v1` (+ `layerrule`) | `hyprctl` (`cm=hdr` / `srgb` + SDR nits) | `hyprsunset` | `ext-data-control-v1` | XDG Portal / `grim+slurp` |
| **KDE Plasma 6 (KWin)** | `wlr-layer-shell-v1` | `ext-background-effect-v1` (6.8+) | `kscreen-doctor` (+ SDR nits) | `org.kde.KWin.NightLight` D-Bus | `ext-data-control-v1` / Klipper D-Bus | XDG Portal |
| **Sway 1.12+** | `wlr-layer-shell-v1` | Translucent opacity fallback | `swaymsg output hdr` (Vulkan) | `wlsunset` / `gammastep` | `ext-data-control-v1` | XDG Portal / `grim+slurp` |
| **Niri** | `wlr-layer-shell-v1` | `ext-background-effect-v1` | Safe passive (until HDR reported) | `wlsunset` / `gammastep` | `ext-data-control-v1` | XDG Portal / `grim+slurp` |
| **GNOME 48+ (Mutter)** | Frameless `xdg-shell` fallback | `ext-background-effect-v1` (Mutter 51+) | `Mutter.DisplayConfig` / `gdctl` | GSettings `night-light-enabled` | Restricted by Mutter (graceful notice) | XDG Portal |
| **COSMIC** | `wlr-layer-shell-v1` | Translucent opacity fallback | Safe passive | Custom command hook | `ext-data-control-v1` | XDG Portal |

---

## Architecture

- **Thin C++/Qt6 Host (`reypanel`):** Native `wlr-layer-shell-unstable-v1` (automatic `xdg-shell` fallback on GNOME), `ext-background-effect-v1` blur, `<5 ms` Unix socket IPC (`$XDG_RUNTIME_DIR/reypanel.sock`), C++ rounded image masking, and lazy tab unloading.
- **Single Async Python Daemon (`dbus-fast`):** Direct D-Bus integration for `NetworkManager` (secure `AddAndActivateConnection`, zero CLI password args) + optional `iwd`, `BlueZ` + `BlueZ.Battery1` + `UPower.Device`, `UPower.PowerProfiles`, `login1.Session.SetBrightness`, `MPRIS2`, and event-driven PipeWire/PulseAudio.
- **XDG & Nix Read-Only Safe:** Strict XDG separation (`$XDG_CONFIG_HOME/reypanel/config.toml`, `$XDG_DATA_HOME/reypanel/`, `$XDG_STATE_HOME/reypanel/`, `$XDG_CACHE_HOME/reypanel/`), safely handling read-only `/nix/store` Home Manager symlinks.

---

## Installation

### Dependencies
- **Core:** Qt 6 (`qt6-base`, `qt6-declarative`, `qt6-wayland`, `qt6-tools`), `wayland`, `layer-shell-qt`, Python 3.11+, `python-dbus-fast`, `python-psutil`.
- **Optional:** `ddcutil` (external brightness, see [docs/ddc-ci.md](docs/ddc-ci.md)), `wl-clipboard >= 2.3.0`, `grim` + `slurp`, `hyprsunset` / `wlsunset`, `ffmpeg` (webcam mirror), `hyprpicker`, `matugen` / `wallust`.

### Quick Local Install (`~/.local`, no root required)
```bash
git clone https://github.com/eknc7/ReyPanel.git
cd ReyPanel
./scripts/install-local.sh
```

### Build from Source (Debian 13 Trixie / Ubuntu 25.04+ / Generic Linux)
See [packaging/debian/README.md](packaging/debian/README.md) for package dependencies and [docs/config.example.toml](docs/config.example.toml) for configuration options:
```bash
git clone https://github.com/eknc7/ReyPanel.git
cd ReyPanel
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
./build/reypanel --demo
```

### Nix Flake & Home Manager
```bash
# Try immediately without installing
nix run github:eknc7/ReyPanel -- --demo
```
For Home Manager, import `inputs.reypanel.homeManagerModules.default` from `github:eknc7/ReyPanel` and set `programs.reypanel.enable = true;`.

### Arch Linux (AUR) — *(Coming soon)*
Packaging files are included under [`packaging/aur/`](packaging/aur/) (`makepkg -si`). Official AUR submission is coming soon:
```bash
# Coming soon once published to AUR:
# yay -S reypanel
# yay -S reypanel-git
```

### Fedora (COPR) — *(Coming soon)*
RPM spec is included under [`packaging/fedora/`](packaging/fedora/). Official COPR repository is coming soon:
```bash
# Coming soon once published to COPR:
# sudo dnf copr enable eknc7/reypanel
# sudo dnf install reypanel
```

---

## Keybind Examples

<details>
<summary><b>Hyprland, Niri, Sway & KDE Plasma 6 snippets</b></summary>

#### Hyprland (`~/.config/hypr/hyprland.conf`)
```ini
exec-once = reypanel --pill
bind = SUPER, D, exec, reypanel toggle
bind = SUPER SHIFT, M, exec, reypanel tab music
layerrule = blur, reypanel
layerrule = ignorealpha 0.2, reypanel
```

#### Niri (`~/.config/niri/config.kdl`)
```kdl
spawn-at-startup "reypanel" "--pill"

binds {
    Mod+D { spawn "reypanel" "toggle"; }
    Mod+Shift+M { spawn "reypanel" "tab" "music"; }
}
```

#### Sway (`~/.config/sway/config`)
```ini
exec reypanel --pill
bindsym $mod+d exec reypanel toggle
bindsym $mod+Shift+m exec reypanel tab music
```

#### KDE Plasma 6
Bind a custom shortcut to `reypanel toggle`, or optionally install the panel trigger applet in `integrations/plasma-trigger/`:
```bash
kpackagetool6 -t Plasma/Applet -i integrations/plasma-trigger
```

</details>

---

## CLI & Live Activity API (For Scripts & Developers)

### CLI & IPC Commands (`<5 ms`)
```bash
reypanel                  # Start resident daemon (hidden until toggled)
reypanel --pill           # Start with top-center Dynamic Island pill
reypanel --demo           # Start in anonymized offline Demo Mode
reypanel toggle           # Toggle control center visibility
reypanel tab <name>       # Open a specific tab (music, controls, shelf, tools, clipboard, taskmgr, ...)
reypanel mirror           # Open under-camera webcam mirror
reypanel prompter         # Open under-camera mini teleprompter
reypanel keywipe          # Start 30s KeyWipe keyboard cleaning lock
reypanel eyedropper       # Pick any screen color via XDG Portal
reypanel --diagnostics    # Print Wayland, D-Bus, and privacy diagnostics JSON
```

### Push Custom Live Activities via CLI
Send progress and status from any shell script, CI hook, backup job, or coding workflow straight into the Dynamic Island:
```bash
# Syntax: reypanel activity set <id> "<title>" [progress 0-100] ["<subtitle>"]
reypanel activity set backup "Restic Backup" 65 "/home"

# Clear when finished
reypanel activity clear backup
```

### Push Custom Live Activities via Session D-Bus (`org.reypanel.LiveActivity`)
```bash
# SetActivity(s id, s title, s subtitle, d progress, s icon, s accent, i ttl_sec) -> b
busctl --user call \
  org.reypanel.LiveActivity \
  /org/reypanel/LiveActivity \
  org.reypanel.LiveActivity \
  SetActivity sssdssi \
  "deploy" "Deploying API" "prod-eu" 78.0 "sparkle" "#19e3eb" 300

# ClearActivity(s id) -> b
busctl --user call \
  org.reypanel.LiveActivity \
  /org/reypanel/LiveActivity \
  org.reypanel.LiveActivity \
  ClearActivity s "deploy"
```

---

## Dynamic Theming (`matugen` / `wallust`)

ReyPanel watches `$XDG_CONFIG_HOME/reypanel/colors.toml` and hot-reloads colors live without restarting. Ready-to-use templates ship in:
- `templates/matugen/reypanel.toml`
- `templates/wallust/reypanel.toml`

---

## License

Licensed under the [MIT License](LICENSE).
