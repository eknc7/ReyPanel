# SPDX-License-Identifier: MIT
"""Base interface and factory for Wayland compositor adapters."""

from __future__ import annotations

import shutil
from dataclasses import asdict, dataclass
from typing import Any

from reypanel.core.cmd import parse_desktop_exec, run_cmd_async, spawn_detached
from reypanel.core.config import ConfigManager


@dataclass
class MonitorInfo:
    id: str
    output: str
    label: str
    brightness: int = 100
    hdrCapable: bool = False
    hdr: bool = False
    sdrNits: int = 250
    ddcAvailable: bool = False
    backend: str = "wayland"

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


class WlrGammaNightLightMixin:
    """Shared wlr-gamma-control-unstable-v1 Night Shift manager (wlsunset / gammastep)."""

    async def get_wlr_night_light(self) -> tuple[bool, bool]:
        """Returns (supported, active)."""
        has_tool = bool(shutil.which("wlsunset") or shutil.which("gammastep"))
        if not has_tool:
            return False, False
        rc_w, _, _ = await run_cmd_async(["pgrep", "-x", "wlsunset"], timeout=1.5)
        if rc_w == 0:
            return True, True
        rc_g, _, _ = await run_cmd_async(["pgrep", "-x", "gammastep"], timeout=1.5)
        return True, rc_g == 0

    async def toggle_wlr_night_light(self, kelvin: int = 4000, day_kelvin: int = 6500) -> dict[str, Any]:
        supported, active = await self.get_wlr_night_light()
        if not supported:
            return {"ok": False, "nightLight": False, "reason": "no_wlr_gamma_tool"}
        if active:
            await run_cmd_async(["pkill", "-x", "wlsunset"], timeout=1.5)
            await run_cmd_async(["pkill", "-x", "gammastep"], timeout=1.5)
            return {"ok": True, "nightLight": False}
        if shutil.which("wlsunset"):
            spawn_detached(["wlsunset", "-t", str(kelvin), "-T", str(max(kelvin + 100, day_kelvin))])
            return {"ok": True, "nightLight": True}
        if shutil.which("gammastep"):
            spawn_detached(["gammastep", "-O", str(kelvin)])
            return {"ok": True, "nightLight": True}
        return {"ok": False, "nightLight": False}


class CompositorAdapter:
    """Compositor-specific adapter for monitors, HDR/SDR, and Night Shift."""

    name: str = "generic"

    def __init__(self, config: ConfigManager) -> None:
        self.config = config

    async def get_monitors(self) -> list[MonitorInfo]:
        return []

    async def set_hdr(self, output: str, enabled: bool) -> dict[str, Any]:
        return {"ok": False, "hdr": False, "reason": "unsupported"}

    async def set_sdr_nits(self, output: str, nits: int) -> dict[str, Any]:
        return {"ok": False, "sdrNits": nits, "reason": "unsupported"}

    async def get_night_light(self) -> tuple[bool, bool]:
        """Returns (supported, active)."""
        custom = str(self.config.get("display", "night_light_command", "") or "").strip()
        return (bool(custom), False)

    async def toggle_night_light(self) -> dict[str, Any]:
        custom = str(self.config.get("display", "night_light_command", "") or "").strip()
        if custom:
            argv = parse_desktop_exec(custom)
            if argv and spawn_detached(argv):
                return {"ok": True, "nightLight": True}
        return {"ok": False, "nightLight": False, "reason": "unsupported"}


def create_adapter(compositor: str, config: ConfigManager) -> CompositorAdapter:
    from .cosmic import CosmicAdapter
    from .gnome import GnomeAdapter
    from .hyprland import HyprlandAdapter
    from .kde import KdeAdapter
    from .niri import NiriAdapter
    from .sway import SwayAdapter

    mapping: dict[str, type[CompositorAdapter]] = {
        "kde": KdeAdapter,
        "hyprland": HyprlandAdapter,
        "sway": SwayAdapter,
        "niri": NiriAdapter,
        "gnome": GnomeAdapter,
        "cosmic": CosmicAdapter,
    }
    cls = mapping.get(compositor, CompositorAdapter)
    return cls(config)
