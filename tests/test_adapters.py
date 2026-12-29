# SPDX-License-Identifier: MIT
"""Unit tests for all 6 Wayland compositor adapters and XDG Portal Screenshot (parent_window='')."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.adapters import ScreenshotPortal, create_adapter
from reypanel.adapters.hyprland import parse_hyprland_monitors
from reypanel.adapters.kde import parse_kscreen_outputs
from reypanel.adapters.niri import parse_niri_outputs
from reypanel.adapters.sway import parse_sway_outputs
from reypanel.core.config import ConfigManager


class TestCompositorAdapters(unittest.IsolatedAsyncioTestCase):
    def setUp(self) -> None:
        self.cfg = ConfigManager()

    def test_kde_kscreen_multi_monitor_parser(self) -> None:
        sample = """
Output: 1 DP-1
\tenabled
\tHDR: enabled
\tSDR brightness: 300 nits
Output: 2 DP-2
\tenabled
\tHDR: incapable
Output: 3 HDMI-A-2
\tdisabled
"""
        mons = parse_kscreen_outputs(sample)
        self.assertEqual(len(mons), 2)
        self.assertEqual(mons[0].output, "DP-1")
        self.assertTrue(mons[0].hdrCapable)
        self.assertTrue(mons[0].hdr)
        self.assertEqual(mons[0].sdrNits, 300)
        self.assertEqual(mons[1].output, "DP-2")
        self.assertFalse(mons[1].hdrCapable)
        self.assertFalse(mons[1].hdr)

    def test_hyprland_monitor_parser_and_hdr_command(self) -> None:
        raw = json.dumps([
            {"name": "DP-1", "description": "OLED 27", "width": 2560, "height": 1440, "refreshRate": 240.0, "x": 0, "y": 0, "scale": 1.0, "colorManagementPreset": "hdr", "sdrBrightness": 1.2}
        ])
        mons, _ = parse_hyprland_monitors(raw)
        self.assertEqual(len(mons), 1)
        self.assertTrue(mons[0].hdr)
        self.assertEqual(mons[0].sdrNits, 300)

    def test_sway_and_niri_parsers(self) -> None:
        sway_mons = parse_sway_outputs(json.dumps([{"name": "DP-1", "make": "LG", "model": "UltraGear", "active": True, "hdr": False}]))
        self.assertEqual(len(sway_mons), 1)
        self.assertTrue(sway_mons[0].hdrCapable)
        self.assertFalse(sway_mons[0].hdr)

        niri_mons = parse_niri_outputs(json.dumps({"DP-1": {"name": "DP-1", "make": "Dell", "model": "U2723"}}))
        self.assertEqual(len(niri_mons), 1)
        self.assertFalse(niri_mons[0].hdrCapable)

    async def test_niri_and_cosmic_hdr_are_safe_passive(self) -> None:
        niri = create_adapter("niri", self.cfg)
        res_n = await niri.set_hdr("DP-1", True)
        self.assertFalse(res_n["ok"])

        cosmic = create_adapter("cosmic", self.cfg)
        res_c = await cosmic.set_hdr("DP-1", True)
        self.assertFalse(res_c["ok"])

    async def test_portal_screenshot_uses_empty_parent_window(self) -> None:
        portal = ScreenshotPortal(self.cfg)
        captured_args = []

        class FakeIface:
            async def call_screenshot(self, parent_window: str, options: dict):
                captured_args.append((parent_window, options))
                return "/org/freedesktop/portal/desktop/request/1"

        class FakeObj:
            def get_interface(self, _name: str):
                return FakeIface()

        class FakeBus:
            def __init__(self, *_a, **_kw):
                pass

            async def connect(self):
                return self

            async def introspect(self, *_a):
                return None

            def get_proxy_object(self, *_a):
                return FakeObj()

            def disconnect(self):
                pass

        with mock.patch("dbus_fast.aio.MessageBus", new=FakeBus):
            res = await portal._capture_via_portal(interactive=True)

        self.assertTrue(res["ok"])
        self.assertEqual(len(captured_args), 1)
        # MUST be empty string "", NEVER "wayland:"
        self.assertEqual(captured_args[0][0], "")
        self.assertTrue(captured_args[0][1]["interactive"].value)


if __name__ == "__main__":
    unittest.main()
