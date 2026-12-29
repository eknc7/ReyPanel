# Hardware DDC/CI Brightness Setup (External Monitors)

Internal laptop screens work out of the box via `org.freedesktop.login1.Session.SetBrightness` (or `org.kde.ScreenBrightness` on KDE Plasma). For external desktop monitors over HDMI/DisplayPort/USB-C, ReyPanel optionally uses **DDC/CI** (`ddcutil-service` D-Bus or async debounced `ddcutil`).

## 1. Install `ddcutil`

- **Arch Linux:** `sudo pacman -S ddcutil`
- **Fedora:** `sudo dnf install ddcutil`
- **Debian / Ubuntu:** `sudo apt install ddcutil`
- **NixOS:** `hardware.i2c.enable = true; environment.systemPackages = [ pkgs.ddcutil ];`

## 2. Enable `i2c-dev` Kernel Module & User Permissions

```bash
sudo modprobe i2c-dev
echo "i2c-dev" | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null

# Create i2c group if absent and add your user
getent group i2c >/dev/null || sudo groupadd --system i2c
sudo usermod -aG i2c "$USER"

# Grant non-root uaccess to /dev/i2c-*
cat <<'EOF' | sudo tee /etc/udev/rules.d/60-ddcutil-i2c.rules >/dev/null
SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", GROUP="i2c", MODE="0660", TAG+="uaccess"
EOF

sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=i2c-dev
```

Log out and back in, then verify with:

```bash
ddcutil detect
reypanel --diagnostics | grep ddcCi
```

> **Tip:** Make sure **DDC/CI** is enabled in your monitor's physical OSD menu. Some monitors lock hardware brightness while HDR mode is active; on KDE/Hyprland/GNOME, ReyPanel automatically switches to compositor SDR brightness control while HDR is enabled.
