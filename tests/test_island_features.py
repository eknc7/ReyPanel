# SPDX-License-Identifier: MIT
"""Unit tests for the 7 Dynamic Island modules: Privacy/Call, PortPop/BT popups, LAN Beam, Live Activity, and Devly/Color."""

from __future__ import annotations

import asyncio
import base64
import json
import sys
import tempfile
import unittest
import urllib.request
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.backends.activities import LiveActivityBackend
from reypanel.backends.hardware_events import HardwarePopupsBackend, read_sysfs_power_snapshot
from reypanel.backends.lanbeam import LanBeamBackend, sanitize_filename
from reypanel.backends.privacy import PrivacyAndCallBackend, parse_source_outputs
from reypanel.backends.tools_extra import decode_devly_snippet, detect_color_value


SAMPLE_SOURCE_OUTPUTS = """Source Output #41
\tDriver: PipeWire
\tCorked: no
\tProperties:
\t\tapplication.name = "Discord"
\t\tapplication.process.binary = "Discord"
\t\tapplication.process.id = "4242"
\t\tmedia.name = "AudioCapture"
Source Output #42
\tDriver: PipeWire
\tCorked: no
\tProperties:
\t\tapplication.name = "pavucontrol"
\t\tapplication.process.binary = "pavucontrol"
\t\tmedia.name = "Peak detect"
"""


class TestDynamicIslandFeatures(unittest.TestCase):
    def test_privacy_mic_parser_and_call_detection(self) -> None:
        apps = parse_source_outputs(SAMPLE_SOURCE_OUTPUTS)
        self.assertEqual(len(apps), 1)
        self.assertEqual(apps[0]["app"], "Discord")

        pb = PrivacyAndCallBackend()
        with mock.patch("reypanel.backends.privacy.shutil.which", return_value="/usr/bin/pactl"):
            with mock.patch("reypanel.backends.privacy.run_cmd_async", return_value=(0, SAMPLE_SOURCE_OUTPUTS, "")):
                with mock.patch("reypanel.backends.privacy.scan_camera_holders", return_value=[]):
                    st, changed = asyncio.run(pb.poll())
        self.assertTrue(changed)
        self.assertTrue(st["micActive"])
        self.assertTrue(st["inCall"])
        self.assertEqual(st["callApp"], "Discord")
        self.assertEqual(st["pulse"], {"kind": "mic", "app": "Discord"})

    def test_sysfs_usb_pd_and_bt_connect_popups(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            usb = root / "ucsi-source-psy-USBC000:001"
            usb.mkdir()
            (usb / "type").write_text("USB\n")
            (usb / "online").write_text("1\n")
            (usb / "usb_type").write_text("C [PD] PD_PPS\n")
            (usb / "voltage_now").write_text("20000000\n")  # 20V
            (usb / "current_now").write_text("3250000\n")   # 3.25A = 65W
            bat = root / "BAT1"
            bat.mkdir()
            (bat / "type").write_text("Battery\n")
            (bat / "capacity").write_text("82\n")
            snap = read_sysfs_power_snapshot(root)
            self.assertTrue(snap["plugged"])
            self.assertTrue(snap["isUsbPd"])
            self.assertEqual(snap["watts"], 65.0)
            self.assertEqual(snap["batteryPercent"], 82)

        hw = HardwarePopupsBackend()
        # Initial baseline emits nothing
        self.assertEqual(hw.check_transitions({"plugged": False, "batteryPercent": 80, "watts": 0.0}, [], ""), [])
        # Plug USB-C 65W + connect LDAC headset + connect Bluetooth mouse simultaneously
        pops = hw.check_transitions(
            {"plugged": True, "isUsbPd": True, "usbType": "PD", "watts": 65.0, "batteryPercent": 82},
            [
                {"mac": "AA:BB:CC:DD:EE:FF", "name": "Studio Headset", "kind": "headset", "isAudio": True, "connected": True, "battery": 90},
                {"mac": "D7:D0:75:84:67:02", "name": "Logi MX Master", "kind": "mouse", "isAudio": False, "connected": True, "battery": 75},
            ],
            "LDAC",
            "bluez_card.AA_BB_CC_DD_EE_FF",
        )
        self.assertEqual(len(pops), 3)
        self.assertEqual(pops[0]["kind"], "power")
        self.assertIn("65W", pops[0]["subtitle"])
        self.assertEqual(pops[1]["kind"], "bluetooth")
        self.assertEqual(pops[1]["subtitle"], "LDAC · 90%")
        self.assertEqual(pops[1]["codec"], "LDAC")
        # Mouse must NEVER show audio codec (LDAC) — only battery percentage or Connected!
        self.assertEqual(pops[2]["kind"], "bluetooth")
        self.assertEqual(pops[2]["subtitle"], "75%")
        self.assertEqual(pops[2]["codec"], "")
        self.assertNotIn("LDAC", pops[2]["subtitle"])

    def test_lan_beam_http_download_and_upload_end_to_end(self) -> None:
        self.assertEqual(sanitize_filename("../../evil/photo.jpg"), "photo.jpg")
        received: list[Path] = []

        async def _run() -> None:
            with tempfile.TemporaryDirectory() as td:
                td_p = Path(td)
                sample = td_p / "hello.txt"
                sample.write_text("hello-reypanel-beam", encoding="utf-8")
                beam = LanBeamBackend(on_file_received=lambda p: received.append(p))
                with mock.patch("reypanel.backends.lanbeam.get_user_dirs", return_value={"DOWNLOAD": td_p}):
                    with mock.patch.object(beam, "_start_localsend_discovery", return_value=None):
                        st = await beam.start()
                        self.assertTrue(st["running"])
                        self.assertGreater(st["port"], 0)

                        # Test sharing a file & downloading over loopback
                        sh = await beam.share_file(str(sample))
                        self.assertTrue(sh["ok"])
                        self.assertGreater(sh["qrSize"], 0)
                        dl_url = sh["url"].replace(f"http://{beam._ip}:", "http://127.0.0.1:")
                        body = await asyncio.to_thread(lambda: urllib.request.urlopen(dl_url, timeout=3).read())
                        self.assertEqual(body, b"hello-reypanel-beam")

                        # Test uploading a file from phone to desktop shelf
                        up_url = f"http://127.0.0.1:{beam._port}/beam/{beam._token}/upload?name=phone_pic.txt"
                        req = urllib.request.Request(up_url, data=b"from-phone", method="POST")
                        resp = await asyncio.to_thread(lambda: json.loads(urllib.request.urlopen(req, timeout=3).read().decode()))
                        self.assertTrue(resp["ok"])
                        self.assertEqual(len(received), 1)
                        self.assertEqual(received[0].read_bytes(), b"from-phone")

                        await beam.stop()

        asyncio.run(_run())

    def test_live_activity_api_set_and_clear(self) -> None:
        la = LiveActivityBackend()
        res = la.set_activity("backup", "Restic Backup", "home", progress=64, ttl_sec=60)
        self.assertTrue(res["ok"])
        self.assertAlmostEqual(res["activity"]["progress"], 0.64)
        self.assertEqual(len(la.get_snapshot()), 1)
        la.clear_activity("backup")
        self.assertEqual(len(la.get_snapshot()), 0)

    def test_devly_offline_decoders_and_color_swatch(self) -> None:
        self.assertEqual(detect_color_value("#19e3eb")["hex"], "#19E3EB")
        self.assertEqual(detect_color_value("rgb(25, 227, 235)")["hex"], "#19E3EB")

        # JWT decode
        hdr = base64.urlsafe_b64encode(b'{"alg":"HS256"}').decode().rstrip("=")
        pay = base64.urlsafe_b64encode(b'{"sub":"rey","role":"dev"}').decode().rstrip("=")
        jwt_res = decode_devly_snippet(f"{hdr}.{pay}.sig")
        self.assertIsNotNone(jwt_res)
        self.assertEqual(jwt_res["kind"], "jwt")
        self.assertIn('"sub": "rey"', jwt_res["decoded"])

        # Unix timestamp
        ts_res = decode_devly_snippet("1700000000")
        self.assertIsNotNone(ts_res)
        self.assertEqual(ts_res["kind"], "timestamp")

        # Base64
        b64 = base64.b64encode(b"Hello ReyPanel!").decode()
        b64_res = decode_devly_snippet(b64)
        self.assertIsNotNone(b64_res)
        self.assertEqual(b64_res["decoded"], "Hello ReyPanel!")

        # Compact JSON
        j_res = decode_devly_snippet('{"a":1,"b":2}')
        self.assertIsNotNone(j_res)
        self.assertEqual(j_res["kind"], "json")


if __name__ == "__main__":
    unittest.main()
