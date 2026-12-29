# SPDX-License-Identifier: MIT
"""Runtime compositor detection and capability routing for ReyPanel."""

from __future__ import annotations

import os
from dataclasses import asdict, dataclass


@dataclass
class Capabilities:
    compositor: str = "unknown"
    session_type: str = "wayland"
    layer_shell: bool = True
    blur_protocol: str = "none"  # "ext-background-effect-v1" | "kde_blur" | "none"
    hdr: bool = False
    sdr_nits: bool = False
    night_light: bool = False
    brightness: bool = False
    ddc_ci: bool = False
    power_profiles: bool = False
    wifi: bool = False
    bluetooth: bool = False
    system_battery: bool = False
    clipboard: bool = False
    clipboard_backend: str = "none"
    screenshot_portal: bool = True
    notifications_owner: str = ""
    notifications_daemon_active: bool = False

    def to_dict(self) -> dict:
        return asdict(self)


def detect_compositor(env: dict[str, str] | None = None) -> str:
    """Detect the active Wayland compositor from standard environment variables."""
    e = env if env is not None else os.environ
    if e.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return "hyprland"
    if e.get("SWAYSOCK"):
        return "sway"
    if e.get("NIRI_SOCKET"):
        return "niri"

    desktop = (e.get("XDG_CURRENT_DESKTOP") or e.get("XDG_SESSION_DESKTOP") or "").lower()
    if "cosmic" in desktop:
        return "cosmic"
    if "kde" in desktop or "plasma" in desktop:
        return "kde"
    if "gnome" in desktop:
        return "gnome"
    if "hyprland" in desktop:
        return "hyprland"
    if "sway" in desktop:
        return "sway"
    if "niri" in desktop:
        return "niri"
    if "labwc" in desktop:
        return "labwc"
    return "unknown"


def default_capabilities_for(compositor: str, env: dict[str, str] | None = None) -> Capabilities:
    e = env if env is not None else os.environ
    session = (e.get("XDG_SESSION_TYPE") or "wayland").lower()
    caps = Capabilities(compositor=compositor, session_type=session)

    if compositor == "gnome":
        caps.layer_shell = False  # GNOME Mutter does not implement wlr-layer-shell
        caps.blur_protocol = "ext-background-effect-v1"
        caps.hdr = True
        caps.night_light = True
        caps.clipboard = False  # Mutter blocks ext/wlr-data-control by default
        caps.clipboard_backend = "gnome-restricted"
    elif compositor == "kde":
        caps.layer_shell = True
        caps.blur_protocol = "ext-background-effect-v1"
        caps.hdr = True
        caps.sdr_nits = True
        caps.night_light = True
        caps.clipboard = True
        caps.clipboard_backend = "ext-data-control-v1"
    elif compositor == "hyprland":
        caps.layer_shell = True
        caps.blur_protocol = "ext-background-effect-v1"
        caps.hdr = True
        caps.sdr_nits = True
        caps.night_light = True
        caps.clipboard = True
        caps.clipboard_backend = "ext-data-control-v1"
    elif compositor == "sway":
        caps.layer_shell = True
        caps.blur_protocol = "none"  # Translucent opacity fallback
        caps.hdr = True
        caps.night_light = True
        caps.clipboard = True
        caps.clipboard_backend = "ext-data-control-v1"
    elif compositor == "niri":
        caps.layer_shell = True
        caps.blur_protocol = "ext-background-effect-v1"
        caps.hdr = False  # Safe passive default until output reports HDR capability
        caps.night_light = True
        caps.clipboard = True
        caps.clipboard_backend = "ext-data-control-v1"
    elif compositor == "cosmic":
        caps.layer_shell = True
        caps.blur_protocol = "none"
        caps.hdr = False
        caps.night_light = False
        caps.clipboard = True
        caps.clipboard_backend = "ext-data-control-v1"
    else:
        caps.layer_shell = True
        caps.blur_protocol = "none"
        caps.hdr = False
        caps.night_light = False
        caps.clipboard = False

    return caps
