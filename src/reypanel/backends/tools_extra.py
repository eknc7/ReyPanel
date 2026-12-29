# SPDX-License-Identifier: MIT
"""Extra desktop micro-utilities: On-demand webcam Mirror (ffmpeg), Wayland Portal Color Picker, and offline Devly decoder."""

from __future__ import annotations

import asyncio
import base64
import datetime
import json
import re
import secrets
import shutil
import subprocess
from pathlib import Path
from typing import Any

from reypanel.backends.dbus_conn import DBusPool
from reypanel.core.cmd import run_cmd_async


def detect_color_value(text: str) -> dict[str, Any] | None:
    """Detect a CSS hex or rgb() color string offline and return normalized hex + rgb."""
    s = (text or "").strip()
    if not s or len(s) > 40:
        return None
    m_hex = re.fullmatch(r"#?([0-9a-fA-F]{6}|[0-9a-fA-F]{3})", s)
    if m_hex and (s.startswith("#") or len(m_hex.group(1)) == 6):
        h = m_hex.group(1)
        if len(h) == 3:
            h = "".join(c * 2 for c in h)
        r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
        return {"hex": f"#{h.upper()}", "rgb": f"rgb({r}, {g}, {b})", "r": r, "g": g, "b": b}
    m_rgb = re.fullmatch(r"rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*[0-9.]+)?\s*\)", s, re.IGNORECASE)
    if m_rgb:
        r, g, b = int(m_rgb.group(1)), int(m_rgb.group(2)), int(m_rgb.group(3))
        if max(r, g, b) <= 255:
            return {"hex": f"#{r:02X}{g:02X}{b:02X}", "rgb": f"rgb({r}, {g}, {b})", "r": r, "g": g, "b": b}
    return None


def decode_devly_snippet(text: str) -> dict[str, Any] | None:
    """Offline developer quick-decoder: JWT, Unix timestamp, JSON, Base64, and Color values."""
    s = (text or "").strip()
    if not s:
        return None

    # 1. Color swatch
    col = detect_color_value(s)
    if col:
        return {"kind": "color", "badge": "COLOR", "decoded": f"{col['hex']} · {col['rgb']}", "color": col["hex"]}

    # 2. JWT token (header.payload.signature)
    if s.count(".") == 2 and s.startswith("eyJ") and len(s) >= 24:
        try:
            parts = s.split(".")
            pad_p = parts[1] + "=" * (-len(parts[1]) % 4)
            payload = json.loads(base64.urlsafe_b64decode(pad_p).decode("utf-8"))
            pretty = json.dumps(payload, indent=2, ensure_ascii=False)
            return {"kind": "jwt", "badge": "JWT", "decoded": pretty}
        except Exception:
            pass

    # 3. Unix epoch timestamp (10-digit seconds or 13-digit milliseconds)
    if re.fullmatch(r"1[4-9]\d{8}", s):
        ts = int(s)
        dt = datetime.datetime.fromtimestamp(ts, tz=datetime.timezone.utc).astimezone()
        return {"kind": "timestamp", "badge": "UNIX", "decoded": dt.strftime("%Y-%m-%d %H:%M:%S %Z")}
    if re.fullmatch(r"1[4-9]\d{11}", s):
        ts = int(s) / 1000.0
        dt = datetime.datetime.fromtimestamp(ts, tz=datetime.timezone.utc).astimezone()
        return {"kind": "timestamp", "badge": "UNIX ms", "decoded": dt.strftime("%Y-%m-%d %H:%M:%S.%f")[:-3] + dt.strftime(" %Z")}

    # 4. Compact JSON object/array
    if (s.startswith("{") and s.endswith("}")) or (s.startswith("[") and s.endswith("]")):
        try:
            parsed = json.loads(s)
            pretty = json.dumps(parsed, indent=2, ensure_ascii=False)
            if pretty != s:
                return {"kind": "json", "badge": "JSON", "decoded": pretty}
        except Exception:
            pass

    # 5. Base64 text (at least 12 chars, valid printable UTF-8)
    if len(s) >= 12 and len(s) % 4 == 0 and re.fullmatch(r"[A-Za-z0-9+/=_-]+", s) and not s.isdigit():
        try:
            raw = base64.b64decode(s, validate=True)
            txt = raw.decode("utf-8")
            if txt and all((c.isprintable() or c in "\r\n\t") for c in txt) and txt.strip() != s:
                return {"kind": "base64", "badge": "B64", "decoded": txt}
        except Exception:
            pass

    return None


class ExtraToolsBackend:
    """Handles Wayland Portal screen eyedropper and on-demand under-camera Mirror capture."""

    def __init__(self, dbus: DBusPool, runtime_dir: Path) -> None:
        self.dbus = dbus
        self.runtime_dir = runtime_dir
        self._mirror_proc: subprocess.Popen[bytes] | None = None
        self._mirror_path = runtime_dir / "reypanel_mirror.jpg"
        self._mirror_seq = 0

    def mirror_pid(self) -> int | None:
        if self._mirror_proc is not None and self._mirror_proc.poll() is None:
            return self._mirror_proc.pid
        return None

    def find_camera_device(self) -> str:
        for i in range(6):
            p = Path(f"/dev/video{i}")
            if p.exists():
                return str(p)
        return ""

    def start_mirror(self) -> dict[str, Any]:
        """Start low-CPU on-demand ffmpeg webcam mirror into tmpfs runtime_dir (stops immediately on close)."""
        if self._mirror_proc is not None and self._mirror_proc.poll() is None:
            return {"ok": True, "active": True, "path": str(self._mirror_path)}
        dev = self.find_camera_device()
        if not dev:
            return {"ok": False, "active": False, "error": "no_camera"}
        if not shutil.which("ffmpeg"):
            return {"ok": False, "active": False, "error": "no_ffmpeg"}

        self.runtime_dir.mkdir(parents=True, exist_ok=True)
        try:
            self._mirror_proc = subprocess.Popen(
                [
                    "ffmpeg",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-f",
                    "v4l2",
                    "-framerate",
                    "12",
                    "-video_size",
                    "320x240",
                    "-i",
                    dev,
                    "-vf",
                    "hflip",
                    "-q:v",
                    "6",
                    "-update",
                    "1",
                    "-atomic_writing",
                    "1",
                    "-y",
                    str(self._mirror_path),
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                shell=False,
            )
            return {"ok": True, "active": True, "path": str(self._mirror_path), "device": dev}
        except OSError as exc:
            return {"ok": False, "active": False, "error": str(exc)}

    def stop_mirror(self) -> dict[str, Any]:
        if self._mirror_proc is not None:
            if self._mirror_proc.poll() is None:
                try:
                    self._mirror_proc.terminate()
                    self._mirror_proc.wait(timeout=1.5)
                except Exception:
                    try:
                        self._mirror_proc.kill()
                    except OSError:
                        pass
            self._mirror_proc = None
        try:
            if self._mirror_path.exists():
                self._mirror_path.unlink()
        except OSError:
            pass
        return {"ok": True, "active": False}

    def mirror_frame(self) -> dict[str, Any]:
        active = self._mirror_proc is not None and self._mirror_proc.poll() is None
        exists = self._mirror_path.exists()
        self._mirror_seq += 1
        return {
            "active": active,
            "ready": active and exists,
            "url": f"file://{self._mirror_path}?seq={self._mirror_seq}" if (active and exists) else "",
        }

    async def pick_screen_color(self) -> dict[str, Any]:
        """Pick any screen pixel color via XDG Desktop Portal (`PickColor`) or `hyprpicker` fallback."""
        # 1. Universal Wayland XDG Desktop Portal Screenshot.PickColor (KDE, GNOME, Hyprland, Sway, Niri)
        bus = await self.dbus.session()
        if bus is not None:
            try:
                from dbus_fast import Variant

                token = f"reypanel_col_{secrets.token_hex(6)}"
                sender = bus.unique_name.lstrip(":").replace(".", "_")
                req_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"

                fut: asyncio.Future[tuple[int, dict[str, Any]]] = asyncio.get_running_loop().create_future()

                def _on_response(response_code: int, results: dict[str, Any]) -> None:
                    if not fut.done():
                        fut.set_result((int(response_code), results))

                intro_req = await bus.introspect("org.freedesktop.portal.Desktop", req_path)
                req_obj = bus.get_proxy_object("org.freedesktop.portal.Desktop", req_path, intro_req)
                req_iface = req_obj.get_interface("org.freedesktop.portal.Request")
                req_iface.on_response(_on_response)

                intro = await bus.introspect("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
                portal = bus.get_proxy_object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", intro)
                ss = portal.get_interface("org.freedesktop.portal.Screenshot")
                await ss.call_pick_color("", {"handle_token": Variant("s", token)})

                code, res = await asyncio.wait_for(fut, timeout=30.0)
                if code == 0 and "color" in res:
                    rgb = res["color"].value
                    r = max(0, min(255, int(round(float(rgb[0]) * 255))))
                    g = max(0, min(255, int(round(float(rgb[1]) * 255))))
                    b = max(0, min(255, int(round(float(rgb[2]) * 255))))
                    hx = f"#{r:02X}{g:02X}{b:02X}"
                    return {"ok": True, "hex": hx, "rgb": f"rgb({r}, {g}, {b})", "r": r, "g": g, "b": b}
                if code == 1:
                    return {"ok": False, "cancelled": True}
            except Exception:
                pass

        # 2. Fallback: hyprpicker (wlroots / Hyprland)
        if shutil.which("hyprpicker"):
            rc, out, _ = await run_cmd_async(["hyprpicker", "-n"], timeout=30.0)
            if rc == 0 and out.strip():
                col = detect_color_value(out.strip())
                if col:
                    return {"ok": True, **col}

        return {"ok": False, "error": "color_picker_unavailable"}
