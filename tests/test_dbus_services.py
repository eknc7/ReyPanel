# SPDX-License-Identifier: MIT
"""Unit tests for opt-in notifications conflict detection, dGPU sleep guard, power profiles, and offline online-backends."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.backends.converter import FileConverterBackend
from reypanel.backends.dbus_conn import DBusPool
from reypanel.backends.lyrics import LyricsBackend, parse_lrc
from reypanel.backends.notifications import NotificationsBackend
from reypanel.backends.power import PowerProfilesBackend
from reypanel.backends.preview import QuickPreviewBackend
from reypanel.backends.screentime import ScreenTimeBackend
from reypanel.backends.storage import StorageBackend, parse_natural_reminder
from reypanel.backends.telemetry import TelemetryBackend, check_dgpu_runtime_status
from reypanel.backends.weather import WeatherBackend
from reypanel.backends.window_state import WindowStateBackend
from reypanel.core.config import ConfigManager
from reypanel.core.xdg import XdgPaths


class TestDBusServicesAndBatteryProtection(unittest.IsolatedAsyncioTestCase):
    def _tmp_env(self, td: str) -> tuple[XdgPaths, ConfigManager, StorageBackend]:
        p = Path(td)
        paths = XdgPaths(p / "cfg", p / "data", p / "state", p / "cache", p / "run")
        paths.ensure_writable_dirs()
        cfg = ConfigManager(paths)
        st = StorageBackend(paths)
        return paths, cfg, st

    async def test_notifications_opt_in_and_conflict_avoidance(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            _, cfg, _ = self._tmp_env(td)
            dbus = DBusPool()
            notif = NotificationsBackend(dbus, cfg)

            # Case 1: Default act_as_daemon = False -> never owns bus even if free
            with mock.patch.object(notif, "detect_owner", return_value=""):
                st = await notif.initialize()
                self.assertFalse(st["daemonActive"])

            # Case 2: User opts in, but Dunst/Plasma already owns org.freedesktop.Notifications -> must NOT hijack
            cfg.set_value("notifications", "act_as_daemon", True, persist=False)
            with mock.patch.object(notif, "detect_owner", return_value="Dunst"):
                st = await notif.initialize()
                self.assertFalse(st["daemonActive"])
                self.assertEqual(st["owner"], "Dunst")

    async def test_dgpu_suspended_never_calls_nvidia_smi(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            pci = Path(td) / "pci"
            gpu = pci / "0000:01:00.0"
            (gpu / "power").mkdir(parents=True)
            (gpu / "class").write_text("0x030000\n", encoding="utf-8")
            (gpu / "vendor").write_text("0x10de\n", encoding="utf-8")
            (gpu / "power" / "runtime_status").write_text("suspended\n", encoding="utf-8")

            vendor, status = check_dgpu_runtime_status(pci)
            self.assertEqual(vendor, "0x10de")
            self.assertEqual(status, "suspended")

            tel = TelemetryBackend(pci_root=pci, drm_root=Path(td) / "drm_empty")
            with mock.patch("reypanel.backends.telemetry.run_cmd_async") as cmd_mock:
                data = await tel.collect(include_gpu=True)
                cmd_mock.assert_not_called()
            self.assertTrue(data["gpuSleeping"])
            self.assertTrue(data["gpuAvailable"])
            self.assertEqual(data["gpuPowerW"], 0.0)

    async def test_power_profiles_graceful_when_service_missing(self) -> None:
        dbus = DBusPool()
        pwr = PowerProfilesBackend(dbus)
        with mock.patch.object(dbus, "system", return_value=None):
            st = await pwr.get_status()
            self.assertFalse(st["available"])
            cyc = await pwr.cycle_profile()
            self.assertFalse(cyc["ok"])

    async def test_offline_weather_and_lyrics_make_zero_network_calls(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            paths, cfg, st = self._tmp_env(td)
            w = WeatherBackend(cfg, st, paths)
            lyr = LyricsBackend(cfg, paths)

            with mock.patch("urllib.request.urlopen") as url_mock:
                w_res = await w.get_weather(force=True)
                l_res = await lyr.get_lyrics("Test Song", "Test Artist")
                t_res = await lyr.translate_lyrics("Test Song", "Test Artist", "tr")
                d_res = await lyr.lookup_track_duration("Test Song", "Test Artist")
                url_mock.assert_not_called()

            self.assertFalse(w_res["enabled"])
            self.assertTrue(l_res.get("offline"))
            self.assertTrue(t_res.get("offline"))
            self.assertTrue(d_res.get("offline"))

    def test_lrc_parser_accuracy(self) -> None:
        lines = parse_lrc("[00:12.50]Line one\n[01:05.125]Line two\n")
        self.assertEqual(len(lines), 2)
        self.assertEqual(lines[0]["timeMs"], 12500)
        self.assertEqual(lines[1]["timeMs"], 65125)

    def test_tasks_crud_and_last_played_persistence(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            _, _, st = self._tmp_env(td)
            res = st.add_task("Ship v0.1.0", "18:00")
            self.assertEqual(len(res["tasks"]), 1)
            tid = res["tasks"][0]["id"]
            self.assertFalse(res["tasks"][0]["done"])
            self.assertEqual(res["tasks"][0]["due"], "18:00")

            toggled = st.toggle_task(tid)
            self.assertTrue(toggled["tasks"][0]["done"])

            deleted = st.delete_task(tid)
            self.assertEqual(len(deleted["tasks"]), 0)

            st.save_last_played("Track A", "Artist B", "", "Player")
            self.assertEqual(st.get_user_state()["lastPlayed"]["title"], "Track A")

    def test_screentime_local_aggregation_and_clear(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            paths, _, _ = self._tmp_env(td)
            sc = ScreenTimeBackend(paths, "hyprland")
            sc.record_seconds("reypanel", 120)  # self-tracking ignored
            sc.record_seconds("firefox", 180)
            sc.record_seconds("kitty", 60)
            summary = sc.get_summary("today")
            self.assertEqual(summary["totalSeconds"], 240)
            self.assertEqual(len(summary["daily"]), 7)
            self.assertEqual(summary["apps"][0]["name"], "firefox")
            self.assertEqual(summary["apps"][0]["fraction"], 1.0)

            cleared = sc.clear()
            self.assertEqual(cleared["totalSeconds"], 0)
            self.assertEqual(cleared["apps"], [])

    async def test_file_converter_rejects_bad_format_or_missing_file(self) -> None:
        conv = FileConverterBackend()
        bad_fmt = await conv.convert("/tmp/nonexistent.png", "exe")
        self.assertFalse(bad_fmt["ok"])
        self.assertEqual(bad_fmt["error"], "unsupported_format")

        missing = await conv.convert("/tmp/definitely_missing_reypanel_file.png", "webp")
        self.assertFalse(missing["ok"])
        self.assertEqual(missing["error"], "file_not_found")

    def test_natural_language_reminder_parser_en_and_tr(self) -> None:
        import datetime

        now = datetime.datetime(2026, 12, 29, 19, 31, 0)
        r1 = parse_natural_reminder("tea in 5 min", now=now)
        self.assertEqual(r1["date"], "2026-12-29")
        self.assertEqual(r1["time"], "19:36")
        self.assertEqual(r1["text"], "tea")

        r2 = parse_natural_reminder("5 dk sonra çay", now=now)
        self.assertEqual(r2["date"], "2026-12-29")
        self.assertEqual(r2["time"], "19:36")
        self.assertEqual(r2["text"], "çay")

        r3 = parse_natural_reminder("tomorrow 09:30 dentist", now=now)
        self.assertEqual(r3["date"], "2026-12-30")
        self.assertEqual(r3["time"], "09:30")
        self.assertEqual(r3["text"], "dentist")

        r4 = parse_natural_reminder("yarın 14.15 toplantı", now=now)
        self.assertEqual(r4["date"], "2026-12-30")
        self.assertEqual(r4["time"], "14:15")
        self.assertEqual(r4["text"], "toplantı")

    def test_window_state_parsers_for_thin_line_and_fullscreen(self) -> None:
        h_fs = WindowStateBackend.parse_hyprland_window({"class": "mpv", "fullscreen": 2, "floating": False, "at": [0, 0]})
        self.assertTrue(h_fs["fullscreen"])

        h_max = WindowStateBackend.parse_hyprland_window({"class": "firefox", "fullscreen": 1, "floating": False, "at": [0, 0]})
        self.assertTrue(h_max["maximized"])
        self.assertFalse(h_max["fullscreen"])

        sway_res = WindowStateBackend.parse_sway_tree(
            {"nodes": [{"focused": True, "type": "con", "app_id": "firefox", "fullscreen_mode": 0, "rect": {"y": 0}}]}
        )
        self.assertTrue(sway_res["maximized"])
        self.assertFalse(sway_res["fullscreen"])

        niri_res = WindowStateBackend.parse_niri_window({"app_id": "firefox", "is_fullscreen": True, "is_floating": False})
        self.assertTrue(niri_res["fullscreen"])

    def test_quick_preview_reads_text_and_directory_safely(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            f = p / "notes.md"
            f.write_text("# Hello ReyPanel\nLine 2\n", encoding="utf-8")
            prev = QuickPreviewBackend()
            res = prev.inspect(str(f))
            self.assertTrue(res["ok"])
            self.assertEqual(res["kind"], "text")
            self.assertIn("Hello ReyPanel", res["textPreview"])

            dres = prev.inspect(str(p))
            self.assertTrue(dres["ok"])
            self.assertEqual(dres["kind"], "dir")
            self.assertEqual(len(dres["dirItems"]), 1)

    def test_defaults_ai_bookmarks_and_accent_persistence(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            _, cfg, _ = self._tmp_env(td)
            self.assertEqual(cfg.get("general", "over_maximized"), "dodge")
            self.assertTrue(cfg.get("general", "hide_in_fullscreen"))
            self.assertGreaterEqual(len(cfg.get("ai", "services", [])), 10)

            self.assertTrue(cfg.set_accent("#bf5af2", persist=True))
            self.assertEqual(cfg.colors["accent"], "#bf5af2")


if __name__ == "__main__":
    unittest.main()
