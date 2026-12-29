# Changelog

All notable changes to ReyPanel will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **7 New Dynamic Island Modules & Live Activities:**
  - **Process-Aware Mic/Camera Privacy Monitor & Active Call Capsule:** Live amber/green privacy dots, momentary app takeover pulse (`Mic · Discord`, `Camera · Firefox`), and a compact active call capsule with live duration and 1-click mic mute.
  - **USB-C PD Wattage (PortPop) & AirPods-Style Bluetooth Connect Cards:** Live hardware popups on charger plug/unplug (negotiated wattage + %) and Bluetooth device connect (device name, active codec, battery %, plus low-battery warnings).
  - **Zero-Cloud LAN Beam on File Shelf:** Opt-in LocalSend-compatible UDP multicast discovery + instant local Wi-Fi HTTP QR send/receive directly to/from the File Shelf (plus 3-zone Quick Drop on the top island).
  - **Live Build / Coding Agent Monitor & External Live Activity API:** Auto-tracks long-running builds (`cmake`, `cargo`, `docker`, `ninja`, `make`, `nix`, `vite`) and CLI coding agents (`claude`, `codex`, `aider`, `opencode`), plus `reypanel activity set|clear` CLI IPC and `org.reypanel.LiveActivity` D-Bus service.
  - **Under-Camera Quick Mirror & Mini Teleprompter:** On-demand low-CPU webcam mirror (`ffmpeg` `/dev/video*` released immediately on close) and smooth auto-scrolling teleprompter right beneath the webcam lens with Notes integration.
  - **Next Event Countdown & Call-Aware 20-20-20 Eye Break Ring:** Upcoming reminder countdown chip (`12m · Meeting`) in the pill and an opt-in 20-20-20 break ring that pauses automatically during calls and fullscreen playback.
  - **Offline Clipboard Devly Decoder, Color Swatch, Screen Eyedropper & KeyWipe:** Auto-detects Hex/RGB colors, JWT, Base64, Unix timestamps, and JSON on clipboard cards; universal Wayland Portal `PickColor` eyedropper; and 30-second exclusive-grab **KeyWipe** keyboard cleaning lock.
- **Dynamic Bluetooth A2DP/LDAC Codec Detection & LDAC Quality Switcher:** Reads available `bluez_card.*` profiles from `pactl list cards` (both profile IDs and localized descriptions such as `codec LDAC` / `çözücü LDAC`) plus live PipeWire `pw-dump` (`api.bluez5.codec` and transport sample rate), displays the true active codec (`LDAC`, `SBC-XQ`, `AAC`, `aptX`, `aptX-HD`, `SBC`) in the status badge, adds compact LDAC bitrate controls (`Auto`, `660k`, `990k`) persisted to `~/.config/wireplumber/wireplumber.conf.d/`, and includes `96 kHz` in the `KHZ` selector without ever resetting the active Bluetooth profile.
- **Original Signature Media Seek Bar (`ReySeekBar`):** Replaced the Material You wavy scrubber with ReyPanel's own bespoke interactive media seek bar featuring 3 selectable styles in Settings → Appearance: **Vernier** (default deterministic track skyline with magnetic Gaussian proximity lift, dual-layer scrub preview, floating frosted-glass timecode pill, and laser-caliper playhead), **Neon** (cathode neon filament, hollow cathode ring, and synchronized micro-dash rail), and **Glass** (refractive liquid-glass lens with velocity squash-and-stretch, traveling specular sheen, and section diamond markers).
- **Full System-Language Localization (11 Languages + Live Switching):** Automatic OS locale detection with built-in Qt Linguist catalogs for English, Turkish, German, French, Spanish, Portuguese, Italian, Russian, Japanese, Korean, and Simplified Chinese, plus instant live `QQmlEngine::retranslate()` switching from Settings → General without restarting.
- **Opt-In System-Language Lyrics & Clipboard Translation:** Automatic source-language detection, zero-config HTTPS MyMemory fallback alongside custom LibreTranslate endpoint support, translation toggle in both compact and expanded lyrics views, inline clipboard text translation, and a dedicated Privacy toggle in Settings.
- **Complete Repository Assets:** Added application SVG icon (`data/icons/`), templated `.desktop` and `systemd` user service files, `docs/config.example.toml`, and `scripts/install-local.sh`.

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
