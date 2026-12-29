# Debian & Ubuntu Packaging Notes

## Minimum Supported Distributions

ReyPanel targets modern Wayland protocols (`ext-background-effect-v1`, `ext-data-control-v1`, `wlr-layer-shell-unstable-v1`) and Qt 6.8+:

- **Debian 13 (Trixie)** or newer
- **Ubuntu 25.04+** / **Ubuntu 26.04 LTS**

> **Why Ubuntu 24.04 LTS is not officially supported:** Ubuntu 24.04 ships older Qt 6.4/GTK4 libraries and `wl-clipboard 2.2.1` (which lacks `ext-data-control-v1` support required on KWin 6.6+ and newer compositors).

## Build & Runtime Dependencies (Debian 13 / Ubuntu 25.04+)

```bash
sudo apt update
sudo apt install -y \
  cmake g++ pkg-config libwayland-bin libwayland-dev wayland-protocols \
  qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-wayland-dev qt6-tools-dev qt6-l10n-tools \
  qml6-module-qtquick qml6-module-qtquick-layouts qml6-module-qtquick-window \
  liblayershellqtinterface-dev \
  python3 python3-dbus-fast python3-psutil

# Optional runtime tools
sudo apt install -y wl-clipboard ddcutil wlsunset grim slurp
```

Build and install into `/usr/local`:

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local
cmake --build build -j"$(nproc)"
sudo cmake --install build
```

## Why Flatpak and AppImage Are Excluded

- **Flatpak:** `bubblewrap` sandboxing blocks direct access to system D-Bus hardware services (`NetworkManager`, `BlueZ`, `UPower.PowerProfiles`, `login1.Session.SetBrightness`), compositor IPC sockets (`$HYPRLAND_INSTANCE_SIGNATURE`, `$SWAYSOCK`, `$NIRI_SOCKET`), and `/dev/i2c-*` DDC/CI devices.
- **AppImage:** Bundling Qt6 Wayland platform plugins and `layer-shell-qt` across mismatched host `glibc` / Wayland / FUSE versions is notoriously fragile and often falls back to XWayland.
