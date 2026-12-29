# ReyPanel

**A standalone, offline-first Wayland Control Center with one-click HDR/SDR toggling — built to work alongside your existing bar without replacing your desktop shell.**

<!-- Replace with a 15–30s silent MP4/WebM recording captured using `reypanel --demo` -->
> **Demo Showcase:** Run `reypanel --demo` to launch ReyPanel in fully anonymized, zero-network Demo Mode for screenshots and recordings.

---

## What ReyPanel Is (and What It Is NOT)

- **It IS** a lightweight, single-shortcut (`reypanel toggle`) Wayland Control Center & 14-module daily toolkit (quick controls, multi-monitor brightness presets `25% / 50% / 75% / 100%`, one-click **HDR/SDR** switching, Night Shift, PipeWire audio & Bluetooth A2DP codec/kHz controls, original **ReySeekBar** media scrubber with 3 interactive styles, synced lyrics & system-language translation, activity monitor with dGPU sleep protection, clipboard history, notes, calendar, file shelf, and quick search).
- **It is NOT** a full desktop shell replacement. Keep your carefully tuned **Waybar**, **Ashell**, **Ironbar**, **KDE Plasma**, or **GNOME** bar untouched.
- **Offline-First Privacy by Default:** Zero outbound network traffic on a default install. All online features (Open-Meteo weather, IP geolocation, LRCLIB lyrics, system-language lyrics/clipboard translation, AI links) are strictly **opt-in**.
- **Automatic System-Language i18n:** Automatically detects your OS locale and ships built-in Qt Linguist translations for **11 languages** (`en`, `tr`, `de`, `fr`, `es`, `pt`, `it`, `ru`, `ja`, `ko`, `zh`) with instant live switching in Settings (no restart required).
- **Notification-Safe:** `org.freedesktop.Notifications` server mode is **opt-in** (`act_as_daemon = false`) with automatic conflict detection so ReyPanel never hijacks Dunst, Mako, SwayNC, KDE Plasma, or GNOME notifications.

---

## Compositor & Feature Compatibility Matrix

| Compositor | Surface Placement | Blur (`ext-background-effect-v1`) | One-Click HDR / SDR | Night Shift | Clipboard History | Region Screenshot |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Hyprland** | `wlr-layer-shell-v1` | `ext-background-effect-v1` (+ `layerrule`) | `hyprctl` (`cm=hdr` / `srgb` + SDR nits) | `hyprsunset` | `ext-data-control-v1` | XDG Portal (`parent_window=""`) / `grim+slurp` |
| **KDE Plasma 6 (KWin)** | `wlr-layer-shell-v1` | `ext-background-effect-v1` (6.8+) | `kscreen-doctor` (+ SDR nits) | `org.kde.KWin.NightLight` D-Bus | `ext-data-control-v1` / Klipper D-Bus | XDG Portal (`parent_window=""`) |
| **Sway 1.12+** | `wlr-layer-shell-v1` | Translucent opacity fallback | `swaymsg output hdr` (Vulkan) | `wlsunset` / `gammastep` | `ext-data-control-v1` | XDG Portal / `grim+slurp` |
| **Niri** | `wlr-layer-shell-v1` | `ext-background-effect-v1` | Safe passive (until output reports HDR) | `wlsunset` / `gammastep` | `ext-data-control-v1` | XDG Portal / `grim+slurp` |
| **GNOME 48+ (Mutter)** | Frameless `xdg-shell` fallback | `ext-background-effect-v1` (Mutter 51+) | `Mutter.DisplayConfig` / `gdctl` | GSettings `night-light-enabled` | Restricted by Mutter (graceful notice) | XDG Portal (`parent_window=""`) |
| **COSMIC** | `wlr-layer-shell-v1` | Translucent opacity fallback | Safe passive (Epoch 2/3 roadmap) | Custom command hook | `ext-data-control-v1` | XDG Portal |

---

## Architecture Highlights

1. **Thin C++/Qt6 Wayland Host (`reypanel`):** Native `wlr-layer-shell-unstable-v1` (with automatic `xdg-shell` fallback on GNOME), `ext-background-effect-v1` blur, `$XDG_RUNTIME_DIR/reypanel.sock` CLI IPC, and lazy QML tab unloading when hidden.
2. **Long-Lived Async Python D-Bus Backend (`dbus-fast`):** Direct D-Bus integration for `NetworkManager` (secure `AddAndActivateConnection`, zero CLI password leaks) + optional `iwd`, `BlueZ` + `BlueZ.Battery1` + `UPower.Device`, `UPower.PowerProfiles` (native Fedora `tuned-ppd` compatibility without requiring `powerprofilesctl`), `login1.Session.SetBrightness`, `MPRIS2`, and event-driven PipeWire/PulseAudio.
3. **dGPU Battery Protection:** Never queries GPU stats while the Activity Monitor tab is closed, and checks `/sys/bus/pci/devices/*/power/runtime_status` before invoking `nvidia-smi` so sleeping hybrid dGPUs stay in RTD3 D3cold (`0W`).
4. **Secret-Safe Clipboard:** Automatically drops entries carrying `x-kde-passwordManagerHint`, KeePassXC, Bitwarden, or 1Password secret MIME types, plus a one-click Pause button for screen sharing.
5. **XDG & Nix Read-Only Safe:** Strict XDG separation (`$XDG_CONFIG_HOME/reypanel/config.toml`, `$XDG_DATA_HOME/reypanel/`, `$XDG_STATE_HOME/reypanel/`, `$XDG_CACHE_HOME/reypanel/`). Safely handles read-only `/nix/store` Home Manager symlinks.

---

## Dependencies

### Core (Required)
- Qt 6 (`qt6-base`, `qt6-declarative`, `qt6-wayland`, `qt6-tools`)
- `wayland`, `layer-shell-qt`
- Python 3.11+, `python-dbus-fast`, `python-psutil`

### Optional (Per-Feature)
- **External monitor brightness:** `ddcutil` (see [docs/ddc-ci.md](docs/ddc-ci.md))
- **Night Shift:** `hyprsunset` (Hyprland) or `wlsunset` / `gammastep` (Sway, Niri)
- **Clipboard history:** `wl-clipboard >= 2.3.0` (recommended for `ext-data-control-v1`)
- **wlroots screenshot fallback:** `grim`, `slurp`
- **Dynamic wallpaper themes:** `matugen` or `wallust`

---

## Installation

### Arch Linux (AUR)
```bash
yay -S reypanel        # stable release
# or
yay -S reypanel-git    # latest main branch
```

### Nix Flake & Home Manager
Try immediately without installing:
```bash
nix run github:reypanel/reypanel -- --demo
```
Or add `inputs.reypanel.homeManagerModules.default` to your Home Manager configuration (`programs.reypanel.enable = true`).

### Fedora (COPR)
```bash
sudo dnf copr enable reypanel/reypanel
sudo dnf install reypanel
```

### Build & Install Locally (`~/.local`, no root required)
```bash
./scripts/install-local.sh
```

### Build from Source (Debian 13 Trixie / Ubuntu 25.04+ / Generic Linux)
See [packaging/debian/README.md](packaging/debian/README.md) for package names and [docs/config.example.toml](docs/config.example.toml) for configuration options, then:
```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build -j"$(nproc)"
./build/reypanel --demo
```

---

## Keybind & Compositor Configuration Examples

### Hyprland (`~/.config/hypr/hyprland.conf`)
```ini
exec-once = reypanel
bind = SUPER, D, exec, reypanel toggle
bind = SUPER SHIFT, M, exec, reypanel tab music
layerrule = blur, reypanel
layerrule = ignorealpha 0.2, reypanel
```

### Niri (`~/.config/niri/config.kdl`)
```kdl
spawn-at-startup "reypanel"

binds {
    Mod+D { spawn "reypanel" "toggle"; }
    Mod+Shift+M { spawn "reypanel" "tab" "music"; }
}
```

### Sway (`~/.config/sway/config`)
```ini
exec reypanel
bindsym $mod+d exec reypanel toggle
bindsym $mod+Shift+m exec reypanel tab music
```

### KDE Plasma 6
Bind a custom shortcut to `reypanel toggle`, or optionally install the lightweight panel trigger in `integrations/plasma-trigger/` (`kpackagetool6 -t Plasma/Applet -i integrations/plasma-trigger`).

---

## CLI & IPC Reference

```bash
reypanel                  # Start resident daemon (hidden until toggled)
reypanel --pill           # Start with optional top-center trigger pill
reypanel --demo           # Start in anonymized offline Demo Mode
reypanel toggle           # Toggle control center visibility (<5ms IPC)
reypanel open             # Open control center
reypanel close            # Hide control center
reypanel tab <name>       # Open directly to: controls, music, taskmgr, widgets, search, calendar, notes, ai, clipboard, shelf, tools, notifications
reypanel pin              # Toggle pinned state
reypanel status           # Print daemon status JSON
reypanel mirror           # Open under-camera quick webcam mirror
reypanel prompter         # Open under-camera mini teleprompter
reypanel keywipe          # Start 30s KeyWipe keyboard cleaning lock
reypanel eyedropper       # Pick any screen color via XDG Portal
reypanel activity set <id> <title> [progress] [subtitle]  # Push custom Live Activity to the pill
reypanel activity clear <id>                              # Clear custom Live Activity
reypanel --diagnostics    # Print environment, Wayland, D-Bus, and privacy diagnostics JSON
```

---

## Dynamic Theming (`matugen` / `wallust`)

ReyPanel watches `$XDG_CONFIG_HOME/reypanel/colors.toml` and hot-reloads colors live without restarting. Ready-to-use templates are included in:
- `templates/matugen/reypanel.toml`
- `templates/wallust/reypanel.toml`

---

## License

Licensed under the [MIT License](LICENSE).
