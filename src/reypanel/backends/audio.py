# SPDX-License-Identifier: MIT
"""Event-driven PipeWire/PulseAudio backend with Bluetooth A2DP codecs, kHz switcher, and wpctl fallback."""

from __future__ import annotations

import asyncio
import re
import shutil
from typing import Any, Awaitable, Callable

from reypanel.core.cmd import c_locale_env, run_cmd_async

CODEC_LABELS: dict[str, tuple[str, str]] = {
    "a2dp-sink-ldac": ("LDAC", "Hi-Res 990k"),
    "a2dp-sink-aptx_hd": ("aptX HD", "576k"),
    "a2dp-sink-aptx_adaptive": ("aptX Adap", "Hi-Res"),
    "a2dp-sink-aptx": ("aptX", "352k"),
    "a2dp-sink-aac": ("AAC", "256k"),
    "a2dp-sink-sbc_xq": ("SBC-XQ", "551k"),
    "a2dp-sink": ("SBC", "328k"),
    "a2dp-sink-sbc": ("SBC", "328k"),
    "bap-sink": ("LC3", "LE Audio"),
}


class AudioBackend:
    """Controls PipeWire/PulseAudio volume, sinks, Bluetooth A2DP codecs, and hardware sample rates."""

    def __init__(self) -> None:
        self._sub_task: asyncio.Task[None] | None = None
        self._sub_proc: asyncio.subprocess.Process | None = None

    def start_event_watcher(self, on_change: Callable[[], Awaitable[None]]) -> None:
        """Subscribe to PipeWire/PulseAudio sink/card/server events reactively without polling."""
        if not shutil.which("pactl"):
            return
        if self._sub_task and not self._sub_task.done():
            return

        async def _watch() -> None:
            try:
                self._sub_proc = await asyncio.create_subprocess_exec(
                    "pactl",
                    "subscribe",
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL,
                    env=c_locale_env(),
                )
                assert self._sub_proc.stdout is not None
                debounce_task: asyncio.Task[None] | None = None

                async def _emit_debounced() -> None:
                    await asyncio.sleep(0.12)
                    await on_change()

                while True:
                    line = await self._sub_proc.stdout.readline()
                    if not line:
                        break
                    txt = line.decode("utf-8", errors="ignore")
                    if any(k in txt for k in ("on sink", "on source", "on card", "on server")):
                        if debounce_task and not debounce_task.done():
                            debounce_task.cancel()
                        debounce_task = asyncio.create_task(_emit_debounced())
            except asyncio.CancelledError:
                pass
            except Exception:
                pass

        self._sub_task = asyncio.create_task(_watch())

    def stop(self) -> None:
        if self._sub_task and not self._sub_task.done():
            self._sub_task.cancel()
        if self._sub_proc and self._sub_proc.returncode is None:
            try:
                self._sub_proc.terminate()
            except OSError:
                pass

    async def get_info(self, bt_peripherals: list[dict[str, Any]] | None = None) -> dict[str, Any]:
        if shutil.which("pactl"):
            return await self._get_info_pactl(bt_peripherals or [])
        if shutil.which("wpctl"):
            return await self._get_info_wpctl()
        return {
            "sinkName": "",
            "sinkDesc": "",
            "volume": 0,
            "muted": False,
            "isBluetooth": False,
            "cardName": "",
            "activeProfile": "",
            "activeCodec": "ALSA",
            "codecs": [],
            "actualRate": 48000,
            "forceRate": 0,
            "rates": [48000],
            "sampleFormat": "",
            "headsetBattery": None,
        }

    async def _get_info_pactl(self, bt_peripherals: list[dict[str, Any]]) -> dict[str, Any]:
        rc, def_out, _ = await run_cmd_async(["pactl", "get-default-sink"], timeout=2.0)
        default_sink = def_out.strip() if rc == 0 else ""
        is_bt = default_sink.startswith("bluez_output.")

        sink_desc = ""
        actual_rate = 48000
        sample_fmt = ""
        volume_pct = 0
        muted = False

        rc, sinks_out, _ = await run_cmd_async(["pactl", "list", "sinks"], timeout=2.5)
        if rc == 0:
            for blk in re.split(r"(?=Sink #\d+)", sinks_out):
                if f"Name: {default_sink}" in blk:
                    m_desc = re.search(r"Description:\s*(.+)", blk)
                    if m_desc:
                        sink_desc = m_desc.group(1).strip()
                    m_spec = re.search(r"Sample Specification:\s*(\S+)\s+\S+\s+(\d+)Hz", blk)
                    if m_spec:
                        sample_fmt = m_spec.group(1)
                        actual_rate = int(m_spec.group(2))
                    m_mute = re.search(r"Mute:\s*(\w+)", blk)
                    if m_mute:
                        muted = m_mute.group(1).lower() == "yes"
                    m_vol = re.search(r"Volume:.*?(\d+)%", blk)
                    if m_vol:
                        volume_pct = max(0, min(100, int(m_vol.group(1))))
                    break

        force_rate = 0
        allowed_rates = [48000]
        if shutil.which("pw-metadata"):
            rc, meta_out, _ = await run_cmd_async(["pw-metadata", "-n", "settings"], timeout=2.0)
            if rc == 0:
                m_fr = re.search(r"key:'clock\.force-rate'\s+value:'(\d+)'", meta_out)
                if m_fr:
                    force_rate = int(m_fr.group(1))
                m_ar = re.search(r"key:'clock\.allowed-rates'\s+value:'\[([^\]]+)\]'", meta_out)
                if m_ar:
                    allowed_rates = [int(x) for x in re.findall(r"\d+", m_ar.group(1))]

        card_name = ""
        active_profile = ""
        active_codec_label = ""
        codecs: list[dict[str, Any]] = []
        if is_bt:
            rc, cards_out, _ = await run_cmd_async(["pactl", "list", "cards"], timeout=2.5)
            if rc == 0:
                addr_u = default_sink.replace("bluez_output.", "").replace(":", "_")
                for blk in re.split(r"(?=Card #\d+)", cards_out):
                    if "bluez_card." in blk and (addr_u in blk or not card_name):
                        m_cn = re.search(r"Name:\s*(bluez_card\.\S+)", blk)
                        if m_cn:
                            card_name = m_cn.group(1)
                        m_ap = re.search(r"Active Profile:\s*(\S+)", blk)
                        if m_ap:
                            active_profile = m_ap.group(1)
                        in_profiles = False
                        for line in blk.splitlines():
                            if line.strip().startswith("Profiles:"):
                                in_profiles = True
                                continue
                            if in_profiles:
                                if line.strip().startswith("Active Profile:"):
                                    break
                                # LC_ALL=C guaranteed: always "sinks:" and "available:"
                                m_p = re.match(r"\s+([\w\-]+):\s+(.+?)\s+\(sinks:\s*(\d+).*available:\s*(\w+)\)", line)
                                if m_p:
                                    prof, _desc, sinks_cnt, avail = m_p.group(1), m_p.group(2), int(m_p.group(3)), m_p.group(4).lower()
                                    if avail == "yes" and sinks_cnt >= 1 and (prof.startswith("a2dp-sink") or prof == "bap-sink"):
                                        lbl, sub = CODEC_LABELS.get(prof, (prof.replace("a2dp-sink-", "").upper(), ""))
                                        codecs.append({"id": prof, "label": lbl, "sub": sub, "active": prof == active_profile})
                                        if prof == active_profile:
                                            active_codec_label = lbl
                        if addr_u in blk:
                            break

        if is_bt:
            supported_rates = [44100, 48000, 96000] if "ldac" in active_profile else [44100, 48000]
        else:
            cand = [44100, 48000, 96000, 192000]
            supported_rates = [r for r in cand if r in allowed_rates] or [48000]
        effective_rates = [r for r in supported_rates if r in allowed_rates] or [actual_rate]

        headset_battery: int | None = None
        for d in bt_peripherals:
            if d.get("kind") == "headset" and (
                not sink_desc or d["name"].lower() in sink_desc.lower() or sink_desc.lower() in d["name"].lower()
            ):
                headset_battery = d.get("percent")
                break

        return {
            "sinkName": default_sink,
            "sinkDesc": sink_desc,
            "volume": volume_pct,
            "muted": muted,
            "micMuted": await self.get_mic_muted(),
            "isBluetooth": is_bt,
            "cardName": card_name,
            "activeProfile": active_profile,
            "activeCodec": active_codec_label or ("ALSA" if not is_bt else "A2DP"),
            "codecs": codecs,
            "actualRate": actual_rate,
            "forceRate": force_rate,
            "rates": effective_rates,
            "sampleFormat": sample_fmt,
            "headsetBattery": headset_battery,
        }

    async def _get_info_wpctl(self) -> dict[str, Any]:
        rc, out, _ = await run_cmd_async(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], timeout=2.0)
        vol = 0
        muted = False
        if rc == 0:
            m = re.search(r"Volume:\s*([0-9.]+)", out)
            if m:
                vol = max(0, min(100, round(float(m.group(1)) * 100)))
            muted = "[MUTED]" in out
        return {
            "sinkName": "@DEFAULT_AUDIO_SINK@",
            "sinkDesc": "Audio Output",
            "volume": vol,
            "muted": muted,
            "isBluetooth": False,
            "cardName": "",
            "activeProfile": "",
            "activeCodec": "PipeWire",
            "codecs": [],
            "actualRate": 48000,
            "forceRate": 0,
            "rates": [48000],
            "sampleFormat": "",
            "headsetBattery": None,
        }

    async def set_volume(self, percent: int) -> dict[str, Any]:
        pct = max(0, min(100, int(round(float(percent)))))
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "0"], timeout=1.5)
            await run_cmd_async(["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{pct}%"], timeout=1.5)
        elif shutil.which("wpctl"):
            await run_cmd_async(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "0"], timeout=1.5)
            await run_cmd_async(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{pct}%"], timeout=1.5)
        return {"ok": True, "volume": pct, "muted": False}

    async def get_mic_muted(self) -> bool:
        if shutil.which("pactl"):
            rc, out, _ = await run_cmd_async(["pactl", "get-source-mute", "@DEFAULT_SOURCE@"], timeout=1.5)
            return rc == 0 and "yes" in out.lower()
        if shutil.which("wpctl"):
            rc, out, _ = await run_cmd_async(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], timeout=1.5)
            return rc == 0 and "[MUTED]" in out
        return False

    async def toggle_mic_mute(self) -> dict[str, Any]:
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"], timeout=1.5)
        elif shutil.which("wpctl"):
            await run_cmd_async(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"], timeout=1.5)
        return {"ok": True, "micMuted": await self.get_mic_muted()}

    async def toggle_mute(self) -> dict[str, Any]:
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"], timeout=1.5)
        elif shutil.which("wpctl"):
            await run_cmd_async(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"], timeout=1.5)
        return await self.get_info()

    async def cycle_sink(self) -> dict[str, Any]:
        if not shutil.which("pactl"):
            return {"ok": False}
        rc, cur_out, _ = await run_cmd_async(["pactl", "get-default-sink"], timeout=2.0)
        cur = cur_out.strip() if rc == 0 else ""
        rc2, list_out, _ = await run_cmd_async(["pactl", "list", "short", "sinks"], timeout=2.0)
        if rc2 != 0:
            return {"ok": False}
        sinks = [line.split("\t")[1] for line in list_out.splitlines() if len(line.split("\t")) >= 2]
        if len(sinks) > 1:
            nxt = sinks[(sinks.index(cur) + 1) % len(sinks)] if cur in sinks else sinks[0]
            await run_cmd_async(["pactl", "set-default-sink", nxt], timeout=2.0)
        return await self.get_info()

    async def set_bt_codec(self, card_name: str, profile_id: str) -> dict[str, Any]:
        if not card_name or not profile_id or not shutil.which("pactl"):
            return {"ok": False}
        rc, _, _ = await run_cmd_async(["pactl", "set-card-profile", card_name, profile_id], timeout=4.0)
        await asyncio.sleep(0.75)
        info = await self.get_info()
        info["ok"] = rc == 0
        return info

    async def set_sample_rate(self, rate_hz: int) -> dict[str, Any]:
        rate = int(rate_hz)
        if rate not in (0, 44100, 48000, 88200, 96000, 176400, 192000) or not shutil.which("pw-metadata"):
            return {"ok": False}
        await run_cmd_async(["pw-metadata", "-n", "settings", "0", "clock.force-rate", str(rate)], timeout=2.5)
        await asyncio.sleep(0.2)
        info = await self.get_info()
        info["ok"] = True
        return info

    async def get_mixer(self) -> dict[str, Any]:
        """Return full audio mixer: all output sinks, real microphone sources, and per-app playback streams."""
        if not shutil.which("pactl"):
            return {"sinks": [], "sources": [], "streams": []}

        rc_ds, def_sink_out, _ = await run_cmd_async(["pactl", "get-default-sink"], timeout=1.5)
        default_sink = def_sink_out.strip() if rc_ds == 0 else ""
        rc_dsrc, def_src_out, _ = await run_cmd_async(["pactl", "get-default-source"], timeout=1.5)
        default_src = def_src_out.strip() if rc_dsrc == 0 else ""

        sinks: list[dict[str, Any]] = []
        rc_s, sinks_out, _ = await run_cmd_async(["pactl", "list", "sinks"], timeout=2.5)
        if rc_s == 0:
            for blk in re.split(r"(?=Sink #\d+)", sinks_out):
                m_name = re.search(r"Name:\s*(\S+)", blk)
                if not m_name:
                    continue
                name = m_name.group(1).strip()
                m_desc = re.search(r"Description:\s*(.+)", blk)
                m_mute = re.search(r"Mute:\s*(\w+)", blk)
                m_vol = re.search(r"Volume:.*?(\d+)%", blk)
                sinks.append(
                    {
                        "name": name,
                        "desc": m_desc.group(1).strip() if m_desc else name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 0,
                        "muted": bool(m_mute and m_mute.group(1).lower() == "yes"),
                        "isDefault": name == default_sink,
                        "isBluetooth": name.startswith("bluez_output."),
                    }
                )

        sources: list[dict[str, Any]] = []
        rc_src, src_out, _ = await run_cmd_async(["pactl", "list", "sources"], timeout=2.5)
        if rc_src == 0:
            for blk in re.split(r"(?=Source #\d+)", src_out):
                m_name = re.search(r"Name:\s*(\S+)", blk)
                if not m_name:
                    continue
                name = m_name.group(1).strip()
                if name.endswith(".monitor"):
                    continue
                m_desc = re.search(r"Description:\s*(.+)", blk)
                m_mute = re.search(r"Mute:\s*(\w+)", blk)
                m_vol = re.search(r"Volume:.*?(\d+)%", blk)
                sources.append(
                    {
                        "name": name,
                        "desc": m_desc.group(1).strip() if m_desc else name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 0,
                        "muted": bool(m_mute and m_mute.group(1).lower() == "yes"),
                        "isDefault": name == default_src,
                    }
                )

        streams: list[dict[str, Any]] = []
        rc_si, si_out, _ = await run_cmd_async(["pactl", "list", "sink-inputs"], timeout=2.5)
        if rc_si == 0:
            for blk in re.split(r"(?=Sink Input #\d+)", si_out):
                m_id = re.search(r"Sink Input #(\d+)", blk)
                if not m_id:
                    continue
                sid = int(m_id.group(1))
                m_app = re.search(r'application\.name\s*=\s*"([^"]+)"', blk)
                m_media = re.search(r'media\.name\s*=\s*"([^"]+)"', blk)
                m_mute = re.search(r"Mute:\s*(\w+)", blk)
                m_vol = re.search(r"Volume:.*?(\d+)%", blk)
                app_name = m_app.group(1).strip() if m_app else f"App #{sid}"
                media_name = m_media.group(1).strip() if m_media else ""
                streams.append(
                    {
                        "id": sid,
                        "appName": app_name,
                        "mediaName": media_name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 100,
                        "muted": bool(m_mute and m_mute.group(1).lower() == "yes"),
                    }
                )

        return {"sinks": sinks, "sources": sources, "streams": streams}

    async def set_default_sink(self, sink_name: str) -> dict[str, Any]:
        if sink_name and shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-default-sink", sink_name], timeout=2.0)
        return {"ok": True, "mixer": await self.get_mixer(), "info": await self.get_info()}

    async def set_default_source(self, source_name: str) -> dict[str, Any]:
        if source_name and shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-default-source", source_name], timeout=2.0)
        return {"ok": True, "mixer": await self.get_mixer()}

    async def set_source_volume(self, percent: int) -> dict[str, Any]:
        pct = max(0, min(100, int(round(float(percent)))))
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "0"], timeout=1.5)
            await run_cmd_async(["pactl", "set-source-volume", "@DEFAULT_SOURCE@", f"{pct}%"], timeout=1.5)
        return {"ok": True, "volume": pct}

    async def set_stream_volume(self, stream_id: int, percent: int) -> dict[str, Any]:
        pct = max(0, min(100, int(round(float(percent)))))
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-sink-input-mute", str(int(stream_id)), "0"], timeout=1.5)
            await run_cmd_async(["pactl", "set-sink-input-volume", str(int(stream_id)), f"{pct}%"], timeout=1.5)
        return {"ok": True, "streamId": int(stream_id), "volume": pct}

    async def toggle_stream_mute(self, stream_id: int) -> dict[str, Any]:
        if shutil.which("pactl"):
            await run_cmd_async(["pactl", "set-sink-input-mute", str(int(stream_id)), "toggle"], timeout=1.5)
        return {"ok": True, "mixer": await self.get_mixer()}
