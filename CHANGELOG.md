# Changelog

All notable changes to ReyPanel will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-28

### Added
- **Standalone C++/Qt6 Wayland Host (`reypanel`)** with native `wlr-layer-shell-unstable-v1`, `ext-background-effect-v1` blur, and automatic frameless `xdg-shell` fallback for GNOME Mutter.
- **Multi-Compositor Adapters:** Hyprland, KDE Plasma 6 (KWin), Sway 1.12+, Niri, GNOME 48+, and COSMIC for one-click HDR/SDR toggling, Night Shift, and multi-monitor discovery.
- **Universal XDG Portal Screenshot:** Uses `org.freedesktop.portal.Screenshot` with `parent_window=""` (avoiding the Plasma 6.7.4 `"wayland:"` rejection) plus optional `grim`+`slurp` fallback.
- **Event-Driven Async D-Bus Backends (`dbus-fast`):** NetworkManager (+ optional `iwd`, secure D-Bus `AddAndActivateConnection` without CLI password leaks), BlueZ + `BlueZ.Battery1` + `UPower.Device`, `UPower.PowerProfiles` (native Fedora `tuned-ppd` compatibility), `login1.Session.SetBrightness` + debounced async DDC/CI, MPRIS2, and PipeWire/PulseAudio with Bluetooth A2DP codec & sample-rate switching.
- **Opt-In Notification Daemon:** Defaults to `act_as_daemon = false` with `org.freedesktop.Notifications` conflict detection for Dunst, Mako, SwayNC, KDE Plasma, and GNOME Shell.
- **dGPU Battery Protection:** Checks PCI `runtime_status` before querying NVIDIA/AMD/Intel GPUs and skips polling while Activity Monitor is closed.
- **Secret-Safe Clipboard History:** `ext-data-control-v1` / Klipper D-Bus backend with automatic exclusion of password manager secret MIME types and a screen-share Pause toggle.
- **Strict Offline-First Privacy:** Zero outbound network traffic by default; all online features (weather, IP geolocation, lyrics, translation, AI links) are opt-in.
- **i18n & Dynamic Theming:** English default source language with complete built-in Turkish (`tr`) Qt Linguist translation; hot-reloading `colors.toml` with `matugen` and `wallust` templates.
- **Offline Demo Mode (`--demo`):** Fully anonymized deterministic mode for safe screenshots and recordings.
- **Packaging & Integrations:** Arch AUR (`PKGBUILD`, `PKGBUILD-git`), Nix Flake + Home Manager module, Fedora COPR + `.packit.yaml`, Debian 13 / Ubuntu 25.04+ guide, and lightweight KDE Plasma 6 trigger (`integrations/plasma-trigger/`).
