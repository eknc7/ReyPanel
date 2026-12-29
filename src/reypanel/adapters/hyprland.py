# SPDX-License-Identifier: MIT
"""Hyprland compositor adapter (hyprctl color management HDR/SDR + hyprsunset Night Shift)."""

from __future__ import annotations

import json
import shutil
from typing import Any

from reypanel.core.cmd import run_cmd_async, spawn_detached

from .base import CompositorAdapter, MonitorInfo


def parse_hyprland_monitors(raw_json: str) -> tuple[list[MonitorInfo], dict[str, dict[str, Any]]]:
    data = json.loads(raw_json)
    monitors: list[MonitorInfo] = []
    raw_map: dict[str, dict[str, Any]] = {}
    for m in data:
        if m.get("disabled"):
            continue
        name = str(m.get("name") or "")
        if not name:
            continue
        raw_map[name] = m
        desc = str(m.get("description") or m.get("model") or name).strip()
        cm = str(m.get("colorManagementPreset") or m.get("cm") or "srgb").lower()
        hdr_on = "hdr" in cm
        # Hyprland exposes HDR support via availableModes / colorManagement or 10-bit capability
        hdr_capable = bool(m.get("hdrSupported", True))
        sdr_mult = float(m.get("sdrBrightness") or 1.0)
        sdr_nits = max(50, min(600, round(sdr_mult * 250)))
        monitors.append(
            MonitorInfo(
                id=name,
                output=name,
                label=desc or name,
                hdrCapable=hdr_capable,
                hdr=hdr_on,
                sdrNits=sdr_nits,
                backend="hyprland",
            )
        )
    return monitors, raw_map


class HyprlandAdapter(CompositorAdapter):
    name = "hyprland"

    def __init__(self, config) -> None:
        super().__init__(config)
        self._raw_monitors: dict[str, dict[str, Any]] = {}

    async def get_monitors(self) -> list[MonitorInfo]:
        if not shutil.which("hyprctl"):
            return []
        rc, out, _ = await run_cmd_async(["hyprctl", "-j", "monitors"], timeout=2.5)
        if rc != 0 or not out.strip():
            return []
        try:
            mons, raw_map = parse_hyprland_monitors(out)
            self._raw_monitors = raw_map
            return mons
        except (ValueError, KeyError):
            return []

    def _build_monitor_spec(self, output: str, hdr: bool, sdr_nits: int = 250) -> str:
        m = self._raw_monitors.get(output, {})
        w = int(m.get("width") or 1920)
        h = int(m.get("height") or 1080)
        hz = float(m.get("refreshRate") or 60.0)
        x = int(m.get("x") or 0)
        y = int(m.get("y") or 0)
        scale = float(m.get("scale") or 1.0)
        base = f"{output},{w}x{h}@{hz:.2f},{x}x{y},{scale:g}"
        if hdr:
            sdr_mult = max(0.5, min(2.4, sdr_nits / 250.0))
            return f"{base},bitdepth,10,cm,hdr,sdrbrightness,{sdr_mult:.2f},sdrsaturation,0.98"
        return f"{base},bitdepth,8,cm,srgb"

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        if not output or not shutil.which("hyprctl"):
            return {"ok": False, "hdr": False}
        if output not in self._raw_monitors:
            await self.get_monitors()
        spec = self._build_monitor_spec(output, enabled)
        rc, _, err = await run_cmd_async(["hyprctl", "keyword", "monitor", spec], timeout=3.0)
        return {"ok": rc == 0, "hdr": enabled if rc == 0 else not enabled, "error": err.strip()}

    async def set_sdr_nits(self, output: str, nits: int) -> dict[str, Any]:
        val = max(50, min(600, int(round(float(nits)))))
        if not output or not shutil.which("hyprctl"):
            return {"ok": False, "sdrNits": val}
        if output not in self._raw_monitors:
            await self.get_monitors()
        spec = self._build_monitor_spec(output, True, sdr_nits=val)
        rc, _, _ = await run_cmd_async(["hyprctl", "keyword", "monitor", spec], timeout=3.0)
        return {"ok": rc == 0, "sdrNits": val}

    async def get_night_light(self) -> tuple[bool, bool]:
        if not shutil.which("hyprsunset"):
            return False, False
        rc, out, _ = await run_cmd_async(["hyprctl", "hyprsunset", "temperature"], timeout=1.5)
        if rc == 0 and out.strip().isdigit():
            return True, int(out.strip()) < 6000
        rc_p, _, _ = await run_cmd_async(["pgrep", "-x", "hyprsunset"], timeout=1.5)
        return True, rc_p == 0

    async def toggle_night_light(self) -> dict[str, Any]:
        if not shutil.which("hyprsunset"):
            return {"ok": False, "nightLight": False, "reason": "hyprsunset_missing"}
        kelvin = int(self.config.get("display", "night_light_kelvin", 4000))
        _, active = await self.get_night_light()
        if active:
            rc, _, _ = await run_cmd_async(["hyprctl", "hyprsunset", "identity"], timeout=2.0)
            if rc != 0:
                await run_cmd_async(["pkill", "-x", "hyprsunset"], timeout=1.5)
            return {"ok": True, "nightLight": False}
        rc, _, _ = await run_cmd_async(["hyprctl", "hyprsunset", "temperature", str(kelvin)], timeout=2.0)
        if rc != 0:
            spawn_detached(["hyprsunset", "-t", str(kelvin)])
        return {"ok": True, "nightLight": True}
