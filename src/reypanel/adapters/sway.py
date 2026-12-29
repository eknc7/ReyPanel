# SPDX-License-Identifier: MIT
"""Sway 1.12+ compositor adapter (swaymsg output hdr + wlsunset/gammastep Night Shift)."""

from __future__ import annotations

import json
import shutil
from typing import Any

from reypanel.core.cmd import run_cmd_async

from .base import CompositorAdapter, MonitorInfo, WlrGammaNightLightMixin


def parse_sway_outputs(raw_json: str) -> list[MonitorInfo]:
    data = json.loads(raw_json)
    monitors: list[MonitorInfo] = []
    for o in data:
        if not o.get("active", True):
            continue
        name = str(o.get("name") or "")
        if not name:
            continue
        make = str(o.get("make") or "").strip()
        model = str(o.get("model") or "").strip()
        label = f"{make} {model}".strip() or name
        # Sway 1.12+ exposes boolean "hdr" field when Vulkan renderer & HDR are supported
        has_hdr_field = "hdr" in o
        hdr_on = bool(o.get("hdr", False))
        monitors.append(
            MonitorInfo(
                id=name,
                output=name,
                label=label,
                hdrCapable=has_hdr_field,
                hdr=hdr_on,
                sdrNits=250,
                backend="sway",
            )
        )
    return monitors


class SwayAdapter(WlrGammaNightLightMixin, CompositorAdapter):
    name = "sway"

    async def get_monitors(self) -> list[MonitorInfo]:
        if not shutil.which("swaymsg"):
            return []
        rc, out, _ = await run_cmd_async(["swaymsg", "-t", "get_outputs"], timeout=2.5)
        if rc != 0 or not out.strip():
            return []
        try:
            return parse_sway_outputs(out)
        except ValueError:
            return []

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        if not output or not shutil.which("swaymsg"):
            return {"ok": False, "hdr": False}
        mode = "on" if enabled else "off"
        rc, _, err = await run_cmd_async(["swaymsg", f"output {output} hdr {mode}"], timeout=2.5)
        return {"ok": rc == 0, "hdr": enabled if rc == 0 else not enabled, "error": err.strip()}

    async def get_night_light(self) -> tuple[bool, bool]:
        return await self.get_wlr_night_light()

    async def toggle_night_light(self) -> dict[str, Any]:
        kelvin = int(self.config.get("display", "night_light_kelvin", 4000))
        day_k = int(self.config.get("display", "night_light_day_kelvin", 6500))
        return await self.toggle_wlr_night_light(kelvin, day_k)
