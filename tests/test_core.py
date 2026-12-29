# SPDX-License-Identifier: MIT
"""Unit tests for compositor routing, capabilities, config hot reload, and demo mode."""

from __future__ import annotations

import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.core.config import ConfigManager
from reypanel.core.demo import DemoBackend
from reypanel.core.router import default_capabilities_for, detect_compositor
from reypanel.core.xdg import XdgPaths


class TestCoreRoutingAndDemo(unittest.TestCase):
    def test_compositor_detection(self) -> None:
        self.assertEqual(detect_compositor({"HYPRLAND_INSTANCE_SIGNATURE": "abc"}), "hyprland")
        self.assertEqual(detect_compositor({"SWAYSOCK": "/run/user/1000/sway.sock"}), "sway")
        self.assertEqual(detect_compositor({"NIRI_SOCKET": "/run/user/1000/niri.sock"}), "niri")
        self.assertEqual(detect_compositor({"XDG_CURRENT_DESKTOP": "KDE"}), "kde")
        self.assertEqual(detect_compositor({"XDG_CURRENT_DESKTOP": "ubuntu:GNOME"}), "gnome")
        self.assertEqual(detect_compositor({"XDG_CURRENT_DESKTOP": "COSMIC"}), "cosmic")

    def test_compositor_capability_fallbacks(self) -> None:
        gnome_caps = default_capabilities_for("gnome", {})
        self.assertFalse(gnome_caps.layer_shell)
        self.assertFalse(gnome_caps.clipboard)

        sway_caps = default_capabilities_for("sway", {})
        self.assertTrue(sway_caps.layer_shell)
        self.assertEqual(sway_caps.blur_protocol, "none")
        self.assertTrue(sway_caps.hdr)

        cosmic_caps = default_capabilities_for("cosmic", {})
        self.assertFalse(cosmic_caps.hdr)
        self.assertFalse(cosmic_caps.night_light)

    def test_colors_hot_reload(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "cfg", p / "data", p / "state", p / "cache", p / "run")
            paths.ensure_writable_dirs()
            cm = ConfigManager(paths)
            self.assertEqual(cm.colors["accent"], "#19e3eb")

            time.sleep(0.02)
            paths.colors_file.write_text('[colors]\naccent = "#ff5500"\n', encoding="utf-8")
            self.assertTrue(cm.reload())
            self.assertEqual(cm.colors["accent"], "#ff5500")

    def test_demo_backend_anonymized_and_interactive(self) -> None:
        demo = DemoBackend()
        disp = demo.get_display_status()
        self.assertEqual(len(disp["monitors"]), 2)
        self.assertIsNone(disp["systemBattery"])
        self.assertFalse(disp["hdr"])

        hdr_res = demo.toggle_hdr(True)
        self.assertTrue(hdr_res["ok"])
        self.assertTrue(hdr_res["hdr"])

        # Switch to SDR-only second monitor: HDR must fail gracefully
        demo.select_monitor("eDP-1")
        hdr_sdr = demo.toggle_hdr(True)
        self.assertFalse(hdr_sdr["ok"])

        tel = demo.get_telemetry()
        self.assertTrue(tel["gpuSleeping"])
        self.assertIn("npu", tel)

        st = demo.get_state()
        self.assertGreaterEqual(len(st["tasks"]), 2)
        self.assertIsNotNone(st["lastPlayed"])

        scr = demo.get_screentime("7d")
        self.assertEqual(len(scr["daily"]), 7)
        self.assertGreater(scr["totalSeconds"], 0)

        det = demo.get_wifi_details()
        self.assertTrue(det["connected"])
        self.assertEqual(det["security"], "WPA3-SAE")

        qr = demo.get_wifi_qr()
        self.assertTrue(qr["ok"])
        self.assertEqual(len(qr["matrix"]), qr["size"])

        mix = demo.get_audio_mixer()
        self.assertGreaterEqual(len(mix["sinks"]), 2)
        self.assertGreaterEqual(len(mix["streams"]), 1)

    def test_qr_encoder_and_network_helpers(self) -> None:
        from reypanel.backends.network import _freq_to_channel, _parse_security_label
        from reypanel.core.qr import encode_qr_matrix, escape_wifi_qr

        self.assertEqual(escape_wifi_qr("My;Net:1"), r"My\;Net\:1")
        mat = encode_qr_matrix("WIFI:T:WPA;S:StudioNet;P:SecretPass123;;")
        n = len(mat)
        self.assertIn(n, (21, 25, 29, 33, 37, 41))
        self.assertEqual(len(mat[0]), n)
        # Top-left finder pattern center 3x3 must be solid dark
        for r in range(2, 5):
            for c in range(2, 5):
                self.assertTrue(mat[r][c])

        self.assertEqual(_freq_to_channel(2412), 1)
        self.assertEqual(_freq_to_channel(5200), 40)
        self.assertEqual(_parse_security_label(0, 0, 0x100), "WPA2-PSK")
        self.assertEqual(_parse_security_label(0, 0, 0x400), "WPA3-SAE")
        self.assertEqual(_parse_security_label(0, 0, 0), "Open")


if __name__ == "__main__":
    unittest.main()
