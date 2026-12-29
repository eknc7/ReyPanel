# SPDX-License-Identifier: MIT
"""Wayland compositor adapters (KDE, Hyprland, Sway, Niri, GNOME, COSMIC) and XDG Portal."""

from .base import CompositorAdapter, MonitorInfo, create_adapter
from .portal import ScreenshotPortal

__all__ = ["CompositorAdapter", "MonitorInfo", "ScreenshotPortal", "create_adapter"]
