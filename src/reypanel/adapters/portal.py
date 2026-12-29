# SPDX-License-Identifier: MIT
"""Universal Wayland Screenshot backend via org.freedesktop.portal.Screenshot (parent_window='')."""

from __future__ import annotations

import asyncio
import shutil
import time
from pathlib import Path
from typing import Any

from reypanel.core.cmd import run_cmd_async
from reypanel.core.config import ConfigManager
from reypanel.core.xdg import get_user_dirs


class ScreenshotPortal:
    """Invokes XDG Desktop Portal Screenshot with empty parent_window '' (never 'wayland:')."""

    def __init__(self, config: ConfigManager) -> None:
        self.config = config

    async def capture(self, mode: str = "region", delay_sec: int = 0) -> dict[str, Any]:
        if delay_sec > 0:
            await asyncio.sleep(min(10, int(delay_sec)))

        prefer_portal = bool(self.config.get("screenshot", "prefer_portal", True))
        fallback_tool = str(self.config.get("screenshot", "fallback_tool", "auto"))

        if prefer_portal and fallback_tool != "grim-slurp":
            res = await self._capture_via_portal(interactive=(mode != "fullscreen"))
            if res.get("ok"):
                return res

        # Optional wlroots fallback (grim + slurp)
        if shutil.which("grim"):
            return await self._capture_via_grim(region=(mode == "region"))

        return {"ok": False, "error": "no_screenshot_backend"}

    async def _capture_via_portal(self, interactive: bool = True) -> dict[str, Any]:
        try:
            from dbus_fast.aio import MessageBus
            from dbus_fast import BusType, Variant

            bus = await MessageBus(bus_type=BusType.SESSION).connect()
            try:
                intro = await bus.introspect("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
                obj = bus.get_proxy_object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", intro)
                iface = obj.get_interface("org.freedesktop.portal.Screenshot")
                # CRITICAL: parent_window MUST be "" (empty string), NEVER "wayland:"
                # to avoid KDE Plasma 6.7.4+ error code 2 rejection.
                options = {
                    "modal": Variant("b", False),
                    "interactive": Variant("b", bool(interactive)),
                }
                req_path = await iface.call_screenshot("", options)
                return {"ok": True, "backend": "xdg-portal", "requestPath": str(req_path)}
            finally:
                bus.disconnect()
        except Exception as exc:
            return {"ok": False, "backend": "xdg-portal", "error": str(exc)}

    async def _capture_via_grim(self, region: bool = True) -> dict[str, Any]:
        pics = get_user_dirs().get("PICTURES", Path.home() / "Pictures")
        out_dir = pics / "Screenshots"
        out_dir.mkdir(parents=True, exist_ok=True)
        out_file = out_dir / f"reypanel-{time.strftime('%Y%m%d-%H%M%S')}.png"

        if region and shutil.which("slurp"):
            rc_s, geom, _ = await run_cmd_async(["slurp"], timeout=30.0)
            if rc_s != 0 or not geom.strip():
                return {"ok": False, "backend": "grim-slurp", "cancelled": True}
            rc, _, err = await run_cmd_async(["grim", "-g", geom.strip(), str(out_file)], timeout=10.0)
        else:
            rc, _, err = await run_cmd_async(["grim", str(out_file)], timeout=10.0)

        if rc == 0:
            return {"ok": True, "backend": "grim", "path": str(out_file)}
        return {"ok": False, "backend": "grim", "error": err.strip()}
