# SPDX-License-Identifier: MIT
"""Tests for system-language detection, lyrics/text translation, and seekbar config."""

from __future__ import annotations

import asyncio
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.backends.lyrics import LyricsBackend, detect_system_language, detect_text_language
from reypanel.core.config import ConfigManager, DEFAULT_CONFIG
from reypanel.core.demo import DemoBackend
from reypanel.core.xdg import XdgPaths


class TestSystemLanguageAndTranslation(unittest.TestCase):
    def test_detect_system_language_env_priority(self) -> None:
        with mock.patch.dict(os.environ, {"LC_ALL": "tr_TR.UTF-8", "LANG": "en_US.UTF-8"}, clear=True):
            self.assertEqual(detect_system_language(), "tr")
        with mock.patch.dict(os.environ, {"LANG": "de_DE.UTF-8"}, clear=True):
            self.assertEqual(detect_system_language(), "de")
        with mock.patch.dict(os.environ, {"LANG": "C.UTF-8"}, clear=True):
            with mock.patch("reypanel.backends.lyrics.locale.getlocale", return_value=(None, None)):
                self.assertEqual(detect_system_language(), "en")

    def test_detect_text_language_scripts_and_latin(self) -> None:
        self.assertEqual(detect_text_language("Seninle her gece yıldızların altında yürürüm"), "tr")
        self.assertEqual(detect_text_language("Soft light across the midnight screen with you"), "en")
        self.assertEqual(detect_text_language("Ich weiß nicht warum die Nacht so still ist"), "de")
        self.assertEqual(detect_text_language("夜の街を歩いて君を探す"), "ja")
        self.assertEqual(detect_text_language("밤하늘 아래 너와 함께 걷고 있어"), "ko")
        self.assertEqual(detect_text_language("夜色温柔地照亮了整座城市"), "zh")
        self.assertEqual(detect_text_language("Тихий свет над ночным городом"), "ru")

    def test_offline_first_translation_stays_disabled_by_default(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "c", p / "d", p / "s", p / "k", p / "r")
            cm = ConfigManager(paths)
            lb = LyricsBackend(cm, paths)
            res = asyncio.run(lb.translate_text("Hello world", "tr"))
            self.assertFalse(res["ok"])
            self.assertTrue(res.get("offline"))

    def test_opt_in_translation_detects_already_target_lang(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "c", p / "d", p / "s", p / "k", p / "r")
            cm = ConfigManager(paths)
            cm.set_value("online", "lyrics_translation_enabled", True, persist=False)
            lb = LyricsBackend(cm, paths)
            res = asyncio.run(lb.translate_text("Bu şarkı zaten Türkçe yazılmış", "tr"))
            self.assertTrue(res["ok"])
            self.assertTrue(res["alreadyTargetLang"])
            self.assertEqual(res["srcLang"], "tr")

    def test_opt_in_lyrics_translation_uses_mymemory_fallback_and_caches(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td)
            paths = XdgPaths(p / "c", p / "d", p / "s", p / "k", p / "r")
            cm = ConfigManager(paths)
            cm.set_value("online", "lyrics_translation_enabled", True, persist=False)
            lb = LyricsBackend(cm, paths)
            lb._save_cache({
                "midnight glass|wayland synth": {
                    "found": True,
                    "synced": True,
                    "lines": [
                        {"timeMs": 1000, "text": "Soft light across the midnight screen"},
                        {"timeMs": 2000, "text": "Silent power in a quiet machine"},
                    ],
                    "translations": {},
                    "srcLang": "en",
                    "ts": 100,
                }
            })

            with mock.patch(
                "reypanel.backends.lyrics._mymemory_translate_lines",
                return_value=["Gece ekranında yumuşak ışık", "Sessiz makinede dingin güç"],
            ) as tr_mock:
                res1 = asyncio.run(lb.translate_lyrics("Midnight Glass", "Wayland Synth", "tr"))
                self.assertTrue(res1["ok"])
                self.assertFalse(res1["alreadyTargetLang"])
                self.assertEqual(len(res1["translatedLines"]), 2)
                self.assertEqual(tr_mock.call_count, 1)

                # Second call must come directly from cache without network call
                res2 = asyncio.run(lb.translate_lyrics("Midnight Glass", "Wayland Synth", "tr"))
                self.assertTrue(res2["ok"])
                self.assertTrue(res2.get("cached"))
                self.assertEqual(tr_mock.call_count, 1)

    def test_default_seekbar_style_and_demo_translation(self) -> None:
        self.assertEqual(DEFAULT_CONFIG["appearance"]["seekbar_style"], "vernier")
        demo = DemoBackend()
        tr_res = demo.translate_demo_lyrics("tr")
        self.assertTrue(tr_res["ok"])
        self.assertFalse(tr_res["alreadyTargetLang"])
        self.assertEqual(len(tr_res["translatedLines"]), 4)


if __name__ == "__main__":
    unittest.main()
