# SPDX-License-Identifier: MIT
"""KDE Plasma 6 / KWin compositor adapter (kscreen-doctor + KWin NightLight D-Bus)."""

from __future__ import annotations

import re
import shutil
from typing import Any

from reypanel.core.cmd import run_cmd_async, strip_ansi

from .base import CompositorAdapter, MonitorInfo


def parse_kscreen_outputs(raw: str) -> list[MonitorInfo]:
    """Parse all enabled outputs, HDR capability/state, and SDR nits from `kscreen-doctor -o`."""
    clean = strip_ansi(raw)
    blocks = re.split(r"(?=Output:\s+\d+)", clean)
    monitors: list[MonitorInfo] = []
    for blk in blocks:
        if not blk.strip().startswith("Output:"):
            continue
        if not re.search(r"^\s+enabled\b", blk, flags=re.MULTILINE):
            continue
        m_out = re.search(r"Output:\s+\d+\s+(\S+)", blk)
        if not m_out:
            continue
        output = m_out.group(1)
        hdr_enabled = bool(re.search(r"HDR:\s*enabled", blk, flags=re.IGNORECASE))
        hdr_capable = hdr_enabled or bool(re.search(r"HDR:\s*(?:disabled|capable|off)", blk, flags=re.IGNORECASE))
        if re.search(r"HDR:\s*incapable", blk, flags=re.IGNORECASE):
            hdr_capable = False
        sdr_nits = 250
        m_sdr = re.search(r"SDR brightness:\s*(\d+)\s*nits", blk, flags=re.IGNORECASE)
        if m_sdr:
            sdr_nits = int(m_sdr.group(1))
        monitors.append(
            MonitorInfo(
                id=output,
                output=output,
                label=output,
                hdrCapable=hdr_capable,
                hdr=hdr_enabled,
                sdrNits=sdr_nits,
                backend="kde",
            )
        )
    return monitors


class KdeAdapter(CompositorAdapter):
    name = "kde"

    async def get_monitors(self) -> list[MonitorInfo]:
        if not shutil.which("kscreen-doctor"):
            return []
        rc, out, _ = await run_cmd_async(["kscreen-doctor", "-o"], timeout=3.0)
        if rc != 0:
            return []
        return parse_kscreen_outputs(out)

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        if not output or not shutil.which("kscreen-doctor"):
            return {"ok": False, "hdr": False, "reason": "kscreen_unavailable"}
        mode = "enable" if enabled else "disable"
        rc, _, err = await run_cmd_async(["kscreen-doctor", f"output.{output}.hdr.{mode}"], timeout=3.5)
        return {"ok": rc == 0, "hdr": enabled if rc == 0 else not enabled, "error": err.strip()}

    async def set_sdr_nits(self, output: str, nits: int) -> dict[str, Any]:
        val = max(50, min(600, int(round(float(nits)))))
        if not output or not shutil.which("kscreen-doctor"):
            return {"ok": False, "sdrNits": val}
        rc, _, _ = await run_cmd_async(["kscreen-doctor", f"output.{output}.sdr-brightness.{val}"], timeout=3.0)
        return {"ok": rc == 0, "sdrNits": val}

    async def get_night_light(self) -> tuple[bool, bool]:
        try:
            from dbus_fast.aio import MessageBus
            from dbus_fast import BusType

            bus = await MessageBus(bus_type=BusType.SESSION).connect()
            try:
                intro = await bus.introspect("org.kde.KWin", "/org/kde/KWin/NightLight")
                obj = bus.get_proxy_object("org.kde.KWin", "/org/kde/KWin/NightLight", intro)
                props = obj.get_interface("org.freedesktop.DBus.Properties")
                running = await props.call_get("org.kde.KWin.NightLight", "running")
                return True, bool(running.value)
            finally:
                bus.disconnect()
        except Exception:
            return False, False

    async def toggle_night_light(self) -> dict[str, Any]:
        try:
            from dbus_fast.aio import MessageBus
            from dbus_fast import BusType

            bus = await MessageBus(bus_type=BusType.SESSION).connect()
            try:
                intro = await bus.introspect("org.kde.KWin", "/org/kde/KWin/NightLight")
                obj = bus.get_proxy_object("org.kde.KWin", "/org/kde/KWin/NightLight", intro)
                props = obj.get_interface("org.freedesktop.DBus.Properties")
                enabled_v = await props.call_get("org.kde.KWin.NightLight", "enabled")
                currently = bool(enabled_v.value)
                new_val = "false" if currently else "true"
                if shutil.which("kwriteconfig6"):
                    await run_cmd_async(
                        ["kwriteconfig6", "--file", "kwinrc", "--group", "NightColor", "--key", "Active", new_val],
                        timeout=2.0,
                    )
                    kwin_intro = await bus.introspect("org.kde.KWin", "/KWin")
                    kwin_obj = bus.get_proxy_object("org.kde.KWin", "/KWin", kwin_intro)
                    kwin_iface = kwin_obj.get_interface("org.kde.KWin")
                    await kwin_iface.call_reconfigure()
                    return {"ok": True, "nightLight": not currently}
                return {"ok": False, "nightLight": currently, "reason": "kwriteconfig6_missing"}
            finally:
                bus.disconnect()
        except Exception as exc:
            return {"ok": False, "nightLight": False, "error": str(exc)}
