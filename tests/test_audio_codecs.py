# SPDX-License-Identifier: MIT
"""Unit tests for dynamic Bluetooth codec detection, LDAC quality persistence, and zero-reset kHz switching."""

from __future__ import annotations

import asyncio
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.backends.audio import (
    AudioBackend,
    identify_codec_key,
    parse_bluez_card_profiles,
    read_ldac_quality_from_config,
    resolve_bluez_profile_for_codec,
    write_ldac_quality_to_config,
)
from reypanel.core.demo import DemoBackend


SAMPLE_TURKISH_LDAC_ON_A2DP_SINK = """Card #137
\tName: bluez_card.74_52_CE_04_79_F1
\tProfiles:
\t\toff: Kapalı (sinks: 0, sources: 0, priority: 0, available: yes)
\t\ta2dp-sink: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü LDAC) (sinks: 1, sources: 0, priority: 133, available: yes)
\t\ta2dp-sink-sbc_xq: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü SBC-XQ) (sinks: 1, sources: 0, priority: 131, available: yes)
\t\ta2dp-sink-sbc: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü SBC) (sinks: 1, sources: 0, priority: 130, available: yes)
\t\ta2dp-sink-aac: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü AAC) (sinks: 1, sources: 0, priority: 129, available: no)
\t\theadset-head-unit: Kulaklık Ana Birimi (HSP/HFP, çözücü MSBC) (sinks: 1, sources: 1, priority: 5, available: yes)
\tActive Profile: a2dp-sink
"""

SAMPLE_MULTI_CODEC_CARD = """Card #42
\tName: bluez_card.AA_BB_CC_DD_EE_FF
\tProfiles:
\t\toff: Off (sinks: 0, sources: 0, priority: 0, available: yes)
\t\ta2dp-sink-sbc: High Fidelity Playback (A2DP Sink, codec SBC) (sinks: 1, sources: 0, priority: 128, available: yes)
\t\ta2dp-sink-sbc_xq: High Fidelity Playback (A2DP Sink, codec SBC-XQ) (sinks: 1, sources: 0, priority: 129, available: yes)
\t\ta2dp-sink-aac: High Fidelity Playback (A2DP Sink, codec AAC) (sinks: 1, sources: 0, priority: 130, available: yes)
\t\ta2dp-sink-aptx: High Fidelity Playback (A2DP Sink, codec aptX) (sinks: 1, sources: 0, priority: 131, available: yes)
\t\ta2dp-sink-aptx_hd: High Fidelity Playback (A2DP Sink, codec aptX HD) (sinks: 1, sources: 0, priority: 132, available: yes)
\t\ta2dp-sink-ldac: High Fidelity Playback (A2DP Sink, codec LDAC) (sinks: 1, sources: 0, priority: 133, available: yes)
\tActive Profile: a2dp-sink-ldac
"""


SAMPLE_FULL_TURKISH_PACTL_CARD = """Kart #83
\tAdı: bluez_card.74_52_CE_04_79_F1
\tProfiller:
\t\toff: Kapalı (alıcılar: 0, kaynaklar: 0, öncelik: 0, kullanılabilir: evet)
\t\ta2dp-sink-sbc: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü SBC) (alıcılar: 1, kaynaklar: 0, öncelik: 132, kullanılabilir: evet)
\t\ta2dp-sink-sbc_xq: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü SBC-XQ) (alıcılar: 1, kaynaklar: 0, öncelik: 131, kullanılabilir: evet)
\t\ta2dp-sink: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü LDAC) (alıcılar: 1, kaynaklar: 0, öncelik: 133, kullanılabilir: evet)
\t\theadset-head-unit: Kulaklık Ana Birimi (HSP/HFP, çözücü MSBC) (alıcılar: 1, kaynaklar: 1, öncelik: 6, kullanılabilir: evet)
\tEtkin Profil: a2dp-sink
\tBağlantı Noktaları:
\t\theadset-output: Kulaklık (tür: Kulaklık, öncelik: 0, kullanılabilir)
"""

SAMPLE_LC_ALL_C_LDAC_ON_A2DP_SINK = """Card #83
\tName: bluez_card.74_52_CE_04_79_F1
\tProfiles:
\t\toff: Off (sinks: 0, sources: 0, priority: 0, available: yes)
\t\ta2dp-sink-sbc: High Fidelity Playback (A2DP Sink, codec SBC) (sinks: 1, sources: 0, priority: 132, available: yes)
\t\ta2dp-sink-sbc_xq: High Fidelity Playback (A2DP Sink, codec SBC-XQ) (sinks: 1, sources: 0, priority: 131, available: yes)
\t\ta2dp-sink: High Fidelity Playback (A2DP Sink, codec LDAC) (sinks: 1, sources: 0, priority: 133, available: yes)
\tActive Profile: a2dp-sink
\tPorts:
\t\theadset-output: Headset (type: Headset, priority: 0, available)
"""


class TestDynamicAudioCodecsAndRates(unittest.TestCase):
    def test_identify_codec_from_localized_a2dp_sink_description(self) -> None:
        self.assertEqual(
            identify_codec_key("a2dp-sink", "Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü LDAC)"),
            "ldac",
        )
        self.assertEqual(
            identify_codec_key("a2dp-sink", "High Fidelity Playback (A2DP Sink, codec LDAC)"),
            "ldac",
        )
        self.assertEqual(
            identify_codec_key("a2dp-sink", "High Fidelity Playback (A2DP Sink, codec aptX HD)"),
            "aptx_hd",
        )
        self.assertEqual(
            identify_codec_key("a2dp-sink", "High Fidelity Playback (A2DP Sink)", live_codec="ldac"),
            "ldac",
        )

    def test_parse_turkish_ldac_on_main_a2dp_sink_profile(self) -> None:
        card, active_prof, codecs, active_lbl, active_key = parse_bluez_card_profiles(
            SAMPLE_TURKISH_LDAC_ON_A2DP_SINK,
            live_codec="ldac",
        )
        self.assertEqual(card, "bluez_card.74_52_CE_04_79_F1")
        self.assertEqual(active_prof, "a2dp-sink")
        self.assertEqual(active_lbl, "LDAC")
        self.assertEqual(active_key, "ldac")
        labels = [c["label"] for c in codecs]
        # AAC had available: no -> excluded; HSP/HFP excluded; SBC, SBC-XQ, LDAC included!
        self.assertEqual(labels, ["SBC", "SBC-XQ", "LDAC"])
        ldac_entry = next(c for c in codecs if c["codecKey"] == "ldac")
        self.assertEqual(ldac_entry["id"], "a2dp-sink")
        self.assertTrue(ldac_entry["active"])

    def test_parse_multi_codec_headset_ordering_and_labels(self) -> None:
        _, _, codecs, active_lbl, active_key = parse_bluez_card_profiles(SAMPLE_MULTI_CODEC_CARD)
        self.assertEqual(active_lbl, "LDAC")
        self.assertEqual(active_key, "ldac")
        self.assertEqual(
            [(c["label"], c["sub"]) for c in codecs],
            [
                ("SBC", "328k"),
                ("SBC-XQ", "551k"),
                ("AAC", ""),
                ("aptX", ""),
                ("aptX-HD", ""),
                ("LDAC", ""),
            ],
        )

    def test_wireplumber_ldac_quality_config_in_place_and_create(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            conf_dir = Path(td)
            # Case 1: create new 90-reypanel-ldac.conf when absent
            out1 = write_ldac_quality_to_config("hq", conf_dir)
            self.assertEqual(out1.name, "90-reypanel-ldac.conf")
            self.assertEqual(read_ldac_quality_from_config(conf_dir), "hq")

            # Case 2: update existing user rule preserving bluez5.codecs
            out1.unlink()
            existing = conf_dir / "10-ldac-hq.conf"
            existing.write_text(
                'monitor.bluez.rules = [\n  { actions = { update-props = {\n'
                '    bluez5.codecs = [ ldac sbc_xq sbc ]\n'
                '    bluez5.a2dp.ldac.quality = "auto"\n'
                '  } } }\n]\n',
                encoding="utf-8",
            )
            out2 = write_ldac_quality_to_config("sq", conf_dir)
            self.assertEqual(out2, existing)
            txt = existing.read_text(encoding="utf-8")
            self.assertIn('bluez5.codecs = [ ldac sbc_xq sbc ]', txt)
            self.assertIn('bluez5.a2dp.ldac.quality = "sq"', txt)
            self.assertEqual(read_ldac_quality_from_config(conf_dir), "sq")

    def test_set_sample_rate_96k_never_touches_bluetooth_profile(self) -> None:
        ab = AudioBackend()
        recorded_cmds: list[list[str]] = []

        async def fake_run(argv: list[str], timeout: float = 2.0):
            recorded_cmds.append(list(argv))
            if argv[:2] == ["pw-metadata", "-n"] and len(argv) >= 6:
                return 0, "", ""
            if argv[:2] == ["pactl", "get-default-sink"]:
                return 0, "bluez_output.74:52:CE:04:79:F1", ""
            if argv[:3] == ["pactl", "list", "sinks"]:
                return (
                    0,
                    "Sink #86\n\tName: bluez_output.74:52:CE:04:79:F1\n\tDescription: Studio Headset\n"
                    "\tSample Specification: float32le 2ch 96000Hz\n\tMute: no\n\tVolume: front-left: 75%\n",
                    "",
                )
            if argv[:2] == ["pw-metadata", "-n"]:
                return (
                    0,
                    "update: id:0 key:'clock.allowed-rates' value:'[ 44100, 48000, 96000 ]' type:''\n"
                    "update: id:0 key:'clock.force-rate' value:'96000' type:''\n",
                    "",
                )
            if argv[:3] == ["pactl", "list", "cards"]:
                return 0, SAMPLE_TURKISH_LDAC_ON_A2DP_SINK, ""
            if argv[:2] == ["pactl", "get-source-mute"]:
                return 0, "Mute: no", ""
            return 0, "", ""

        with mock.patch("reypanel.backends.audio.run_cmd_async", side_effect=fake_run):
            with mock.patch.object(
                ab,
                "_inspect_pipewire_bluez",
                return_value={"liveCodec": "ldac", "internalRate": 96000, "ldacQuality": "hq", "enumProfiles": []},
            ):
                with mock.patch("reypanel.backends.audio.shutil.which", return_value="/usr/bin/tool"):
                    res = asyncio.run(ab.set_sample_rate(96000))

        self.assertTrue(res["ok"])
        self.assertEqual(res["activeCodec"], "LDAC")
        self.assertTrue(res["ldacActive"])
        self.assertEqual(res["actualRate"], 96000)
        self.assertIn(96000, res["rates"])
        self.assertEqual(res["ldacQuality"], "hq")
        # CRITICAL: set-card-profile must NEVER be invoked during sample rate changes
        for cmd in recorded_cmds:
            self.assertNotIn("set-card-profile", cmd)
            self.assertNotIn("a2dp-sink-sbc_xq", cmd)
        self.assertIn(["pw-metadata", "-n", "settings", "0", "clock.force-rate", "96000"], recorded_cmds)

    def test_demo_ldac_quality_switcher(self) -> None:
        demo = DemoBackend()
        info = demo.set_ldac_quality("hq")
        self.assertTrue(info["ok"])
        self.assertEqual(info["ldacQuality"], "hq")
        self.assertTrue(info["ldacActive"])
        self.assertIn(96000, info["rates"])

    def test_parse_full_turkish_pactl_headers_and_profiles(self) -> None:
        card, active_prof, codecs, active_lbl, active_key = parse_bluez_card_profiles(
            SAMPLE_FULL_TURKISH_PACTL_CARD,
        )
        self.assertEqual(card, "bluez_card.74_52_CE_04_79_F1")
        self.assertEqual(active_prof, "a2dp-sink")
        self.assertEqual(active_lbl, "LDAC")
        self.assertEqual(active_key, "ldac")
        by_key = {c["codecKey"]: c for c in codecs}
        self.assertEqual(by_key["sbc"]["id"], "a2dp-sink-sbc")
        self.assertEqual(by_key["sbc_xq"]["id"], "a2dp-sink-sbc_xq")
        self.assertEqual(by_key["ldac"]["id"], "a2dp-sink")
        self.assertTrue(by_key["ldac"]["active"])
        self.assertFalse(by_key["sbc_xq"]["active"])

    def test_lc_all_c_active_a2dp_sink_ldac_not_overwritten_by_stale_live_codec(self) -> None:
        _, active_prof, codecs, active_lbl, active_key = parse_bluez_card_profiles(
            SAMPLE_LC_ALL_C_LDAC_ON_A2DP_SINK,
            live_codec="sbc_xq",
        )
        self.assertEqual(active_prof, "a2dp-sink")
        self.assertEqual(active_lbl, "LDAC")
        self.assertEqual(active_key, "ldac")
        ldac_entry = next(c for c in codecs if c["codecKey"] == "ldac")
        self.assertEqual(ldac_entry["id"], "a2dp-sink")
        self.assertTrue(ldac_entry["active"])

    def test_resolve_bluez_profile_dynamically_for_ldac_sbc_xq_sbc(self) -> None:
        # Even if caller requests 'a2dp-sink-ldac', dynamically resolve actual token before ':' ('a2dp-sink')
        self.assertEqual(
            resolve_bluez_profile_for_codec(SAMPLE_FULL_TURKISH_PACTL_CARD, "", "a2dp-sink-ldac", "ldac"),
            ("bluez_card.74_52_CE_04_79_F1", "a2dp-sink", "ldac"),
        )
        self.assertEqual(
            resolve_bluez_profile_for_codec(SAMPLE_LC_ALL_C_LDAC_ON_A2DP_SINK, "", "a2dp-sink-sbc_xq", "sbc_xq"),
            ("bluez_card.74_52_CE_04_79_F1", "a2dp-sink-sbc_xq", "sbc_xq"),
        )
        self.assertEqual(
            resolve_bluez_profile_for_codec(SAMPLE_LC_ALL_C_LDAC_ON_A2DP_SINK, "", "a2dp-sink-sbc", "sbc"),
            ("bluez_card.74_52_CE_04_79_F1", "a2dp-sink-sbc", "sbc"),
        )
        # Fallback to bare a2dp-sink if LDAC profile isn't found in card output
        self.assertEqual(
            resolve_bluez_profile_for_codec("", "bluez_card.AA_BB_CC_DD_EE_FF", "a2dp-sink-ldac", "ldac"),
            ("bluez_card.AA_BB_CC_DD_EE_FF", "a2dp-sink", "ldac"),
        )

    def test_set_bt_codec_sends_dynamic_a2dp_sink_and_detects_rejection(self) -> None:
        ab = AudioBackend()
        sent_cmds: list[list[str]] = []
        active_now = {"profile": "a2dp-sink-sbc_xq", "accept_ldac": True}

        async def fake_run(argv: list[str], timeout: float = 2.0):
            sent_cmds.append(list(argv))
            if argv[:2] == ["pactl", "set-card-profile"]:
                if argv[3] == "a2dp-sink" and not active_now["accept_ldac"]:
                    return 1, "", "Failure: Invalid argument"
                active_now["profile"] = argv[3]
                return 0, "", ""
            if argv[:3] == ["pactl", "list", "cards"]:
                return 0, SAMPLE_LC_ALL_C_LDAC_ON_A2DP_SINK.replace(
                    "Active Profile: a2dp-sink",
                    f"Active Profile: {active_now['profile']}",
                ), ""
            if argv[:2] == ["pactl", "get-default-sink"]:
                return 0, "bluez_output.74:52:CE:04:79:F1", ""
            if argv[:3] == ["pactl", "list", "sinks"]:
                return (
                    0,
                    "Sink #86\n\tName: bluez_output.74:52:CE:04:79:F1\n\tDescription: Studio Headset\n"
                    "\tSample Specification: float32le 2ch 48000Hz\n\tMute: no\n\tVolume: front-left: 75%\n",
                    "",
                )
            if argv[:2] == ["pw-metadata", "-n"]:
                return 0, "update: id:0 key:'clock.allowed-rates' value:'[ 44100, 48000, 96000 ]' type:''\n", ""
            if argv[:2] == ["pactl", "get-source-mute"]:
                return 0, "Mute: no", ""
            return 0, "", ""

        with mock.patch("reypanel.backends.audio.run_cmd_async", side_effect=fake_run):
            with mock.patch("reypanel.backends.audio.asyncio.sleep", new=mock.AsyncMock()):
                with mock.patch.object(
                    ab,
                    "_inspect_pipewire_bluez",
                    return_value={"liveCodec": "", "internalRate": 0, "ldacQuality": "auto", "enumProfiles": []},
                ):
                    with mock.patch("reypanel.backends.audio.shutil.which", return_value="/usr/bin/tool"):
                        res_ok = asyncio.run(
                            ab.set_bt_codec("bluez_card.74_52_CE_04_79_F1", "a2dp-sink-ldac", "ldac")
                        )
                        self.assertIn(
                            ["pactl", "set-card-profile", "bluez_card.74_52_CE_04_79_F1", "a2dp-sink"],
                            sent_cmds,
                        )
                        self.assertTrue(res_ok["ok"])
                        self.assertTrue(res_ok["switched"])
                        self.assertEqual(res_ok["activeCodec"], "LDAC")
                        self.assertTrue(res_ok["ldacActive"])

                        # Now simulate BlueZ/PipeWire rejecting LDAC switch (stays on SBC-XQ)
                        active_now["profile"] = "a2dp-sink-sbc_xq"
                        active_now["accept_ldac"] = False
                        res_rej = asyncio.run(
                            ab.set_bt_codec("bluez_card.74_52_CE_04_79_F1", "a2dp-sink", "ldac")
                        )
                        self.assertFalse(res_rej["ok"])
                        self.assertFalse(res_rej["switched"])
                        self.assertEqual(res_rej["activeCodec"], "SBC-XQ")
                        self.assertIn("Invalid argument", res_rej["switchError"])


if __name__ == "__main__":
    unittest.main()
