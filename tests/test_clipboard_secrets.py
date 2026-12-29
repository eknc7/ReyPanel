# SPDX-License-Identifier: MIT
"""Unit tests for Wayland clipboard secret MIME exclusion and GNOME restriction handling."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.backends.clipboard import ClipboardBackend, classify_clipboard_text, is_secret_clipboard
from reypanel.backends.dbus_conn import DBusPool
from reypanel.backends.storage import StorageBackend
from reypanel.core.config import ConfigManager
from reypanel.core.xdg import XdgPaths


class TestClipboardSecurity(unittest.IsolatedAsyncioTestCase):
    def test_secret_mime_detection(self) -> None:
        self.assertTrue(is_secret_clipboard(["text/plain", "x-kde-passwordManagerHint"]))
        self.assertTrue(is_secret_clipboard(["text/plain;charset=utf-8", "application/x-keepassxc-secret"]))
        self.assertTrue(is_secret_clipboard(["application/vnd.1password.secret"]))
        self.assertTrue(is_secret_clipboard(["application/x-bitwarden-secret"]))
        self.assertFalse(is_secret_clipboard(["text/plain", "text/plain;charset=utf-8", "UTF8_STRING"]))

    async def test_secret_and_paused_entries_never_recorded(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "cfg", p / "data", p / "state", p / "cache", p / "run")
            cfg = ConfigManager(paths)
            st = StorageBackend(paths)
            cb = ClipboardBackend(DBusPool(), cfg, st, "hyprland")

            # Secret entry must be rejected
            self.assertFalse(cb.record_entry("super-secret-pass", ["text/plain", "x-kde-passwordManagerHint"]))
            # Normal text accepted
            self.assertTrue(cb.record_entry("hello wayland", ["text/plain"]))
            # Paused mode rejects everything
            cb.toggle_paused()
            self.assertFalse(cb.record_entry("screen-share-text", ["text/plain"]))

            res = await cb.get_items()
            texts = [it["text"] for it in res["items"]]
            self.assertEqual(texts, ["hello wayland"])
            self.assertIn("timestamp", res["items"][0])
            self.assertIn("imagePath", res["items"][0])

            # Delete entry works cleanly
            cb.delete_entry("hello wayland")
            res2 = await cb.get_items()
            self.assertEqual(res2["items"], [])

    async def test_gnome_mutter_graceful_unavailable(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "cfg", p / "data", p / "state", p / "cache", p / "run")
            cb = ClipboardBackend(DBusPool(), ConfigManager(paths), StorageBackend(paths), "gnome")
            res = await cb.get_items()
            self.assertFalse(res["available"])
            self.assertEqual(res["backend"], "gnome-restricted")

    def test_classification(self) -> None:
        self.assertEqual(classify_clipboard_text("https://example.org"), "link")
        self.assertEqual(classify_clipboard_text("plain note"), "text")


if __name__ == "__main__":
    unittest.main()
