# SPDX-License-Identifier: MIT
"""GNOME 48+ Mutter adapter (DisplayConfig D-Bus / gdctl HDR + GSettings Night Light)."""

from __future__ import annotations

import shutil
from typing import Any

from reypanel.core.cmd import run_cmd_async

from .base import CompositorAdapter, MonitorInfo


class GnomeAdapter(CompositorAdapter):
    name = "gnome"

    async def get_monitors(self) -> list[MonitorInfo]:
        try:
            from dbus_fast.aio import MessageBus
            from dbus_fast import BusType

            bus = await MessageBus(bus_type=BusType.SESSION).connect()
            try:
                intro = await bus.introspect("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig")
                obj = bus.get_proxy_object("org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig", intro)
                iface = obj.get_interface("org.gnome.Mutter.DisplayConfig")
                _serial, monitors_raw, _logical, _props = await iface.call_get_current_state()
                result: list[MonitorInfo] = []
                for mon in monitors_raw:
                    # mon = ((connector, vendor, product, serial), modes, props)
                    spec, _modes, props = mon
                    connector = str(spec[0])
                    product = str(spec[2] or spec[1] or connector).strip()
                    color_mode = int(props.get("color-mode", type("V", (), {"value": 0})()).value) if "color-mode" in props else 0
                    supported_modes = props.get("supported-color-modes")
                    hdr_capable = bool(supported_modes and 1 in list(supported_modes.value))
                    result.append(
                        MonitorInfo(
                            id=connector,
                            output=connector,
                            label=product or connector,
                            hdrCapable=hdr_capable,
                            hdr=(color_mode == 1),
                            sdrNits=250,
                            backend="gnome",
                        )
                    )
                return result
            finally:
                bus.disconnect()
        except Exception:
            return []

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        if not output or not shutil.which("gdctl"):
            return {"ok": False, "hdr": False, "reason": "gdctl_unavailable"}
        mode = "bt2100" if enabled else "default"
        rc, _, err = await run_cmd_async(["gdctl", "set", "--logical-monitor", "--monitor", output, "--color-mode", mode], timeout=3.5)
        return {"ok": rc == 0, "hdr": enabled if rc == 0 else not enabled, "error": err.strip()}

    async def get_night_light(self) -> tuple[bool, bool]:
        if not shutil.which("gsettings"):
            return False, False
        rc, out, _ = await run_cmd_async(
            ["gsettings", "get", "org.gnome.settings-daemon.plugins.color", "night-light-enabled"],
            timeout=2.0,
        )
        if rc != 0:
            return False, False
        return True, out.strip().lower() == "true"

    async def toggle_night_light(self) -> dict[str, Any]:
        supported, active = await self.get_night_light()
        if not supported:
            return {"ok": False, "nightLight": False}
        nxt = "false" if active else "true"
        rc, _, _ = await run_cmd_async(
            ["gsettings", "set", "org.gnome.settings-daemon.plugins.color", "night-light-enabled", nxt],
            timeout=2.0,
        )
        return {"ok": rc == 0, "nightLight": not active if rc == 0 else active}
