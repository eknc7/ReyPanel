# SPDX-License-Identifier: MIT
"""USB-C PD / AC power plug popups (PortPop) and AirPods-style Bluetooth device connect live cards."""

from __future__ import annotations

from pathlib import Path
from typing import Any


def read_sysfs_power_snapshot(ps_root: Path | None = None) -> dict[str, Any]:
    """Read AC/USB-C online state, negotiated PD wattage, and battery percentage from Linux sysfs."""
    root = ps_root or Path("/sys/class/power_supply")
    ac_online = False
    usb_pd_online = False
    usb_type = ""
    usb_watts = 0.0
    bat_percent = -1
    bat_power_w = 0.0
    bat_status = ""

    if not root.exists():
        return {
            "plugged": False,
            "isUsbPd": False,
            "usbType": "",
            "watts": 0.0,
            "batteryPercent": -1,
            "batteryStatus": "",
        }

    def _read_txt(p: Path) -> str:
        try:
            return p.read_text(encoding="utf-8", errors="ignore").strip()
        except OSError:
            return ""

    def _read_int(p: Path) -> int:
        raw = _read_txt(p)
        try:
            return int(raw)
        except ValueError:
            return 0

    for dev in sorted(root.iterdir()):
        if not dev.is_dir():
            continue
        ptype = _read_txt(dev / "type").lower()
        if ptype == "battery":
            cap = _read_int(dev / "capacity")
            if 0 <= cap <= 100 and bat_percent < 0:
                bat_percent = cap
            bat_status = _read_txt(dev / "status") or bat_status
            p_uw = abs(_read_int(dev / "power_now"))
            if p_uw > 0:
                bat_power_w = round(p_uw / 1_000_000.0, 1)
            else:
                v_uv = abs(_read_int(dev / "voltage_now"))
                i_ua = abs(_read_int(dev / "current_now"))
                if v_uv > 0 and i_ua > 0:
                    bat_power_w = round((v_uv * i_ua) / 1_000_000_000_000.0, 1)
        elif ptype == "mains":
            if _read_int(dev / "online") == 1:
                ac_online = True
        elif ptype.startswith("usb"):
            if _read_int(dev / "online") == 1:
                usb_pd_online = True
                raw_ut = _read_txt(dev / "usb_type")
                if "[" in raw_ut and "]" in raw_ut:
                    usb_type = raw_ut.split("[", 1)[1].split("]", 1)[0].strip()
                elif raw_ut:
                    usb_type = raw_ut.split()[0]
                v_uv = abs(_read_int(dev / "voltage_now"))
                i_ua = abs(_read_int(dev / "current_now"))
                p_uw = abs(_read_int(dev / "power_now"))
                if p_uw > 0:
                    usb_watts = round(p_uw / 1_000_000.0, 1)
                elif v_uv > 0 and i_ua > 0:
                    usb_watts = round((v_uv * i_ua) / 1_000_000_000_000.0, 1)

    plugged = ac_online or usb_pd_online
    watts = usb_watts if usb_watts > 0.5 else bat_power_w
    return {
        "plugged": plugged,
        "isUsbPd": usb_pd_online,
        "usbType": usb_type,
        "watts": watts,
        "batteryPercent": bat_percent,
        "batteryStatus": bat_status,
    }


def _norm_bt_mac(raw: str) -> str:
    """Extract uppercase colon-separated MAC from either 'AA:BB:...' or 'bluez_card.AA_BB_...'."""
    import re

    m = re.search(r"([0-9A-Fa-f]{2}(?:[:_][0-9A-Fa-f]{2}){5})", raw or "")
    return m.group(1).replace("_", ":").upper() if m else ""


def _is_audio_bt_device(dev: dict[str, Any]) -> bool:
    """Return True strictly for Bluetooth audio output devices (headset/headphones/speaker), never mice/keyboards."""
    if "isAudio" in dev:
        return bool(dev.get("isAudio"))
    kind = str(dev.get("kind") or "").strip().lower()
    if kind in ("mouse", "keyboard", "gamepad", "input", "device"):
        return False
    if kind in ("headset", "headphones", "audio", "speaker"):
        return True
    name_low = str(dev.get("name") or "").lower()
    if any(k in name_low for k in ("mouse", "fare", "keyboard", "klavye", "trackpad", "gamepad", "controller")):
        return False
    return any(k in name_low for k in ("headphone", "headset", "earbud", "buds", "airpods", "speaker", "audio", "kulak"))


class HardwarePopupsBackend:
    """Detects power-adapter plug/unplug and Bluetooth device connect/low-battery transitions."""

    def __init__(self) -> None:
        self._initialized = False
        self._prev_plugged: bool | None = None
        self._prev_bt_connected: dict[str, dict[str, Any]] = {}
        self._low_bat_warned: set[str] = set()

    def check_transitions(
        self,
        power_snap: dict[str, Any],
        bt_devices: list[dict[str, Any]],
        active_codec: str = "",
        active_audio_mac: str = "",
    ) -> list[dict[str, Any]]:
        """Compare current hardware snapshot against previous state and return popup payloads."""
        popups: list[dict[str, Any]] = []
        plugged = bool(power_snap.get("plugged"))
        audio_mac_norm = _norm_bt_mac(active_audio_mac)
        connected_bt = {
            str(d.get("mac") or d.get("name") or ""): dict(d)
            for d in (bt_devices or [])
            if d.get("connected")
        }

        if not self._initialized:
            self._initialized = True
            self._prev_plugged = plugged
            self._prev_bt_connected = connected_bt
            return []

        # 1. USB-C PD / AC Power plug & unplug popup
        if self._prev_plugged is not None and plugged != self._prev_plugged:
            watts = float(power_snap.get("watts") or 0.0)
            pct = int(power_snap.get("batteryPercent") if power_snap.get("batteryPercent") is not None else -1)
            is_pd = bool(power_snap.get("isUsbPd"))
            utype = str(power_snap.get("usbType") or "")
            if plugged:
                title = f"USB-C {utype}" if (is_pd and utype) else ("USB-C Power" if is_pd else "Power Connected")
                parts = []
                if watts >= 1.0:
                    parts.append(f"{watts:.0f}W" if watts >= 10 else f"{watts:.1f}W")
                if pct >= 0:
                    parts.append(f"{pct}%")
                popups.append(
                    {
                        "kind": "power",
                        "title": title,
                        "subtitle": " · ".join(parts) if parts else "Charging",
                        "percent": pct,
                        "watts": watts,
                        "plugged": True,
                        "accent": "#30d158",
                    }
                )
            else:
                popups.append(
                    {
                        "kind": "power",
                        "title": "On Battery",
                        "subtitle": f"{pct}%" if pct >= 0 else "Unplugged",
                        "percent": pct,
                        "watts": 0.0,
                        "plugged": False,
                        "accent": "#ff9f0a",
                    }
                )
        self._prev_plugged = plugged

        # 2. Bluetooth device connect popup (AirPods-style live card)
        for key, dev in connected_bt.items():
            name = str(dev.get("name") or "Bluetooth")
            bat = dev.get("battery")
            bat_int = int(bat) if bat is not None else -1
            dev_mac = _norm_bt_mac(str(dev.get("mac") or key))
            is_audio = _is_audio_bt_device(dev)
            if key not in self._prev_bt_connected:
                # Only attach audio codec (LDAC / SBC-XQ / etc.) to actual Bluetooth audio devices
                # AND only if the newly connected device matches the active Bluetooth audio sink (when known).
                show_codec = (
                    is_audio
                    and bool(active_codec)
                    and active_codec not in ("ALSA", "PipeWire")
                    and (not audio_mac_norm or not dev_mac or dev_mac == audio_mac_norm)
                )
                dev_codec = active_codec if show_codec else ""
                parts = []
                if dev_codec:
                    parts.append(dev_codec)
                if bat_int >= 0:
                    parts.append(f"{bat_int}%")
                popups.append(
                    {
                        "kind": "bluetooth",
                        "deviceKind": str(dev.get("kind") or ("headset" if is_audio else "device")),
                        "title": name,
                        "subtitle": " · ".join(parts) if parts else "Connected",
                        "percent": bat_int,
                        "codec": dev_codec,
                        "accent": "#19e3eb",
                    }
                )
            elif 0 <= bat_int <= 15 and key not in self._low_bat_warned:
                self._low_bat_warned.add(key)
                popups.append(
                    {
                        "kind": "low_battery",
                        "title": name,
                        "subtitle": f"Low Battery · {bat_int}%",
                        "percent": bat_int,
                        "accent": "#ff453a",
                    }
                )
            elif bat_int > 20 and key in self._low_bat_warned:
                self._low_bat_warned.discard(key)

        self._prev_bt_connected = connected_bt
        return popups
