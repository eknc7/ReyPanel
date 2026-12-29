# SPDX-License-Identifier: MIT
"""Niri compositor adapter (niri msg outputs + wlsunset/gammastep + safe passive HDR)."""

from __future__ import annotations

import json
import shutil
from typing import Any

from reypanel.core.cmd import run_cmd_async

from .base import CompositorAdapter, MonitorInfo, WlrGammaNightLightMixin


def parse_niri_outputs(raw_json: str) -> list[MonitorInfo]:
    data = json.loads(raw_json)
    monitors: list[MonitorInfo] = []
    entries = data.values() if isinstance(data, dict) else data
    for o in entries:
        name = str(o.get("name") or "")
        if not name:
            continue
        make = str(o.get("make") or "").strip()
        model = str(o.get("model") or "").strip()
        label = f"{make} {model}".strip() or name
        # Safe passive default on Niri unless explicit HDR capability is advertised
        hdr_capable = bool(o.get("hdr_supported", False))
        hdr_on = bool(o.get("hdr", False))
        monitors.append(
            MonitorInfo(
                id=name,
                output=name,
                label=label,
                hdrCapable=hdr_capable,
                hdr=hdr_on,
                sdrNits=250,
                backend="niri",
            )
        )
    return monitors


class NiriAdapter(WlrGammaNightLightMixin, CompositorAdapter):
    name = "niri"

    async def get_monitors(self) -> list[MonitorInfo]:
        if not shutil.which("niri"):
            return []
        rc, out, _ = await run_cmd_async(["niri", "msg", "-j", "outputs"], timeout=2.5)
        if rc != 0 or not out.strip():
            return []
        try:
            return parse_niri_outputs(out)
        except ValueError:
            return []

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        # Niri HDR is experimental/unsupported in stable releases: safe passive no-op
        return {"ok": False, "hdr": False, "reason": "niri_hdr_unsupported"}

    async def get_night_light(self) -> tuple[bool, bool]:
        return await self.get_wlr_night_light()

    async def toggle_night_light(self) -> dict[str, Any]:
        kelvin = int(self.config.get("display", "night_light_kelvin", 4000))
        day_k = int(self.config.get("display", "night_light_day_kelvin", 6500))
        return await self.toggle_wlr_night_light(kelvin, day_k)
