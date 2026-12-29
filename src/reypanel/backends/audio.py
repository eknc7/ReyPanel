# SPDX-License-Identifier: MIT
"""Event-driven PipeWire/PulseAudio backend with dynamic Bluetooth A2DP/LDAC codecs, LDAC quality, kHz switcher, and fast HUD events."""

from __future__ import annotations

import asyncio
import json
import os
import re
import shutil
from pathlib import Path
from typing import Any, Awaitable, Callable

from reypanel.core.cmd import c_locale_env, run_cmd_async

# Canonical codec specs: codec_key -> (display_label, sub_label, sort_order)
CODEC_SPECS: dict[str, tuple[str, str, int]] = {
    "sbc": ("SBC", "328k", 10),
    "sbc_xq": ("SBC-XQ", "551k", 20),
    "aac": ("AAC", "", 30),
    "aptx": ("aptX", "", 40),
    "aptx_ll": ("aptX-LL", "", 45),
    "aptx_hd": ("aptX-HD", "", 50),
    "aptx_adaptive": ("aptX-Adap", "", 55),
    "lc3": ("LC3", "", 60),
    "ldac": ("LDAC", "", 70),
}

# Ordered regex patterns (most specific first) to extract codec from profile descriptions or PipeWire names
_CODEC_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("ldac", re.compile(r"\bldac\b", re.IGNORECASE)),
    ("aptx_hd", re.compile(r"\baptx[-_\s]?hd\b", re.IGNORECASE)),
    ("aptx_adaptive", re.compile(r"\baptx[-_\s]?adapt(?:ive)?\b", re.IGNORECASE)),
    ("aptx_ll", re.compile(r"\baptx[-_\s]?ll\b", re.IGNORECASE)),
    ("aptx", re.compile(r"\baptx\b", re.IGNORECASE)),
    ("aac", re.compile(r"\baac\b", re.IGNORECASE)),
    ("sbc_xq", re.compile(r"\bsbc[-_\s]?xq\b", re.IGNORECASE)),
    ("lc3", re.compile(r"\blc3\b", re.IGNORECASE)),
    ("sbc", re.compile(r"\bsbc\b", re.IGNORECASE)),
]

VALID_LDAC_QUALITIES = ("auto", "sq", "hq")


def normalize_codec_key(raw: str) -> str:
    """Normalize a raw codec string (e.g. 'sbc-xq', 'LDAC', 'aptx_hd') into a canonical key."""
    txt = (raw or "").strip().lower()
    if not txt:
        return ""
    for key, pat in _CODEC_PATTERNS:
        if pat.search(txt):
            return key
    cleaned = re.sub(r"[^a-z0-9_]+", "_", txt).strip("_")
    return cleaned


def identify_codec_from_description(description: str) -> str:
    """Extract canonical codec key strictly from a profile description (supports EN 'codec X' and TR 'çözücü X')."""
    desc = (description or "").strip()
    if not desc:
        return ""
    m_explicit = re.search(r"(?:codec|çözücü)\s+([A-Za-z0-9\-_ ]+?)(?:[),]|$)", desc, re.IGNORECASE)
    if m_explicit:
        k = normalize_codec_key(m_explicit.group(1))
        if k:
            return k
    for key, pat in _CODEC_PATTERNS:
        if pat.search(desc):
            return key
    return ""


def identify_codec_key(profile_id: str, description: str = "", live_codec: str = "") -> str:
    """Identify the real Bluetooth codec from profile description first, then profile ID, then live PipeWire codec."""
    desc_key = identify_codec_from_description(description)
    if desc_key:
        return desc_key

    pid = (profile_id or "").strip().lower()
    if pid == "bap-sink":
        return "lc3"
    if pid.startswith("a2dp-sink-"):
        suffix = pid[len("a2dp-sink-") :]
        k = normalize_codec_key(suffix)
        if k:
            return k

    # Bare `a2dp-sink` with no codec in description: trust live PipeWire api.bluez5.codec if available
    if pid == "a2dp-sink" and live_codec:
        k = normalize_codec_key(live_codec)
        if k:
            return k

    return "sbc" if pid == "a2dp-sink" else normalize_codec_key(pid.replace("a2dp-sink-", ""))


def codec_display(codec_key: str) -> tuple[str, str, int]:
    """Return (label, sub_label, sort_order) for a canonical codec key."""
    if codec_key in CODEC_SPECS:
        return CODEC_SPECS[codec_key]
    nice = codec_key.replace("_", "-").upper() if codec_key else "A2DP"
    return (nice, "", 80)


def normalize_ldac_quality(raw: str) -> str:
    """Normalize WirePlumber LDAC quality ('auto' | 'abr' | 'sq' | 'hq') into ('auto' | 'sq' | 'hq')."""
    v = (raw or "").strip().lower()
    if v in ("hq", "990", "990k", "high"):
        return "hq"
    if v in ("sq", "660", "660k", "standard"):
        return "sq"
    return "auto"


def extract_mac_underscore(text: str) -> str:
    """Extract normalized XX_XX_XX_XX_XX_XX MAC address from a BlueZ sink/card name."""
    m = re.search(r"([0-9A-Fa-f]{2}(?:[:_][0-9A-Fa-f]{2}){5})", text or "")
    if not m:
        return ""
    return m.group(1).replace(":", "_").upper()


def parse_bluez_card_profiles(
    card_block: str,
    live_codec: str = "",
    enum_profiles: list[dict[str, Any]] | None = None,
) -> tuple[str, str, list[dict[str, Any]], str, str]:
    """Parse available A2DP/BAP codecs from a `pactl list cards` block (+ optional pw-dump EnumProfile).

    Supports both `LC_ALL=C` English (`Name:`, `Profiles:`, `Active Profile:`, `available: yes`)
    and Turkish (`Adı:`, `Profiller:`, `Etkin Profil:`, `kullanılabilir: evet`) pactl output.

    Returns (card_name, active_profile, codecs_list, active_codec_label, active_codec_key).
    """
    m_cn = re.search(r"(?:Name|Adı|Ad):\s*(bluez_card\.\S+)", card_block)
    card_name = m_cn.group(1).strip() if m_cn else ""

    m_ap = re.search(r"(?:Active Profile|Etkin Profil):\s*(\S+)", card_block)
    active_profile = m_ap.group(1).strip() if m_ap else ""

    raw_profiles: list[tuple[str, str]] = []
    in_profiles = False
    for line in card_block.splitlines():
        stripped = line.strip()
        if stripped.startswith(("Profiles:", "Profiller:")):
            in_profiles = True
            continue
        if in_profiles:
            if stripped.startswith(("Active Profile:", "Etkin Profil:", "Ports:", "Bağlantı Noktaları:")):
                break
            # Matches both English (`sinks: 1, ... available: yes`) and Turkish (`alıcılar: 1, ... kullanılabilir: evet`)
            m_p = re.match(
                r"^\s+([^\s:]+):\s+(.+?)\s+\((?:sinks|alıcılar):\s*(\d+).*?(?:available|kullanılabilir):\s*(\w+)\)",
                line,
            )
            if m_p:
                prof, desc, sinks_cnt, avail = (
                    m_p.group(1).strip(),
                    m_p.group(2).strip(),
                    int(m_p.group(3)),
                    m_p.group(4).strip().lower(),
                )
                if avail in ("yes", "evet", "true") and sinks_cnt >= 1 and (prof.startswith("a2dp-sink") or prof == "bap-sink"):
                    raw_profiles.append((prof, desc))

    # Merge any available A2DP/BAP profiles reported by pw-dump EnumProfile if missing from pactl output
    seen_ids = {p for p, _ in raw_profiles}
    for ep in enum_profiles or []:
        ep_name = str(ep.get("name") or "").strip()
        ep_desc = str(ep.get("description") or "").strip()
        ep_avail = str(ep.get("available") or "").strip().lower()
        if ep_name and ep_name not in seen_ids and ep_avail in ("yes", "evet", "true", "unknown", "") and (
            ep_name.startswith("a2dp-sink") or ep_name == "bap-sink"
        ):
            raw_profiles.append((ep_name, ep_desc))
            seen_ids.add(ep_name)

    live_key = normalize_codec_key(live_codec) if live_codec else ""

    by_codec: dict[str, dict[str, Any]] = {}
    active_codec_key = ""
    active_codec_label = ""

    for prof, desc in raw_profiles:
        is_active = prof == active_profile
        # Description (e.g. "codec LDAC" / "çözücü LDAC") is authoritative for bare `a2dp-sink`;
        # fall back to live PipeWire api.bluez5.codec only when the description carries no codec name.
        desc_key = identify_codec_from_description(desc)
        if desc_key:
            ckey = desc_key
        elif is_active and live_key and prof == "a2dp-sink":
            ckey = live_key
        else:
            ckey = identify_codec_key(prof, desc, live_codec if is_active else "")
        lbl, sub, order = codec_display(ckey)

        entry = {
            "id": prof,
            "codecKey": ckey,
            "label": lbl,
            "sub": sub,
            "active": is_active,
            "_order": order,
        }
        prev = by_codec.get(ckey)
        # Prefer the active profile (or specific profile ID if neither is active)
        if prev is None or is_active or (not prev["active"] and prof != "a2dp-sink" and prev["id"] == "a2dp-sink"):
            by_codec[ckey] = entry

        if is_active:
            active_codec_key = ckey
            active_codec_label = lbl

    # Ground-truth fallback from PipeWire api.bluez5.codec if active_profile didn't match parsed list
    if live_key and (not active_codec_key or active_codec_key == "a2dp"):
        active_codec_key = live_key
        active_codec_label = codec_display(live_key)[0]
        if live_key in by_codec:
            for item in by_codec.values():
                item["active"] = item["codecKey"] == live_key
        elif active_profile.startswith("a2dp-sink") or active_profile == "bap-sink":
            lbl, sub, order = codec_display(live_key)
            by_codec[live_key] = {
                "id": active_profile,
                "codecKey": live_key,
                "label": lbl,
                "sub": sub,
                "active": True,
                "_order": order,
            }

    codecs_sorted = sorted(by_codec.values(), key=lambda x: (x["_order"], x["label"]))
    codecs_out = [
        {"id": c["id"], "codecKey": c["codecKey"], "label": c["label"], "sub": c["sub"], "active": c["active"]}
        for c in codecs_sorted
    ]
    return card_name, active_profile, codecs_out, active_codec_label, active_codec_key


def resolve_bluez_profile_for_codec(
    cards_out: str,
    target_card: str = "",
    requested_profile: str = "",
    requested_codec: str = "",
) -> tuple[str, str, str]:
    """Dynamically resolve the real card name and profile ID (token before ':') from `pactl list cards`.

    For example, when LDAC is requested and the card exposes
    `a2dp-sink: Yüksek Kaliteli Çalma (A2DP Alıcı, çözücü LDAC)` or
    `a2dp-sink: High Fidelity Playback (A2DP Sink, codec LDAC)`,
    this returns `(card_name, "a2dp-sink", "ldac")` instead of hardcoding `a2dp-sink-ldac`.
    Falls back to `a2dp-sink` if LDAC is requested and not found in the block.
    """
    matched_blk = ""
    fallback_blk = ""
    target_card_clean = (target_card or "").strip()
    target_mac = extract_mac_underscore(target_card_clean)

    for blk in re.split(r"(?=(?:Card|Kart)\s+#\d+)", cards_out or ""):
        if "bluez_card." not in blk:
            continue
        if not fallback_blk:
            fallback_blk = blk
        if target_card_clean and target_card_clean in blk:
            matched_blk = blk
            break
        if target_mac and target_mac in blk.upper():
            matched_blk = blk
            break

    blk = matched_blk or fallback_blk
    card_name = target_card_clean
    codecs: list[dict[str, Any]] = []
    if blk:
        parsed_card, _, codecs, _, _ = parse_bluez_card_profiles(blk)
        if parsed_card:
            card_name = parsed_card

    req_prof = (requested_profile or "").strip()
    desired_key = normalize_codec_key(requested_codec) if requested_codec else ""
    if not desired_key and req_prof:
        if req_prof == "a2dp-sink":
            # Look up whichever codec is bound to bare `a2dp-sink` on this card
            for c in codecs:
                if c.get("id") == "a2dp-sink":
                    desired_key = str(c.get("codecKey") or "")
                    break
        else:
            desired_key = identify_codec_key(req_prof, "")

    if desired_key:
        for c in codecs:
            if c.get("codecKey") == desired_key and c.get("id"):
                return card_name, str(c["id"]), desired_key

    # If the caller passed an exact available profile ID on this card, preserve it
    if req_prof:
        for c in codecs:
            if c.get("id") == req_prof:
                return card_name, req_prof, str(c.get("codecKey") or desired_key)

    # Fallback profile names if not present in the card output
    if desired_key == "ldac":
        return card_name, "a2dp-sink", "ldac"
    if desired_key == "sbc_xq":
        return card_name, "a2dp-sink-sbc_xq", "sbc_xq"
    if desired_key == "sbc":
        return card_name, "a2dp-sink-sbc", "sbc"
    return card_name, req_prof, desired_key


def wireplumber_conf_dir() -> Path:
    cfg_home = os.environ.get("XDG_CONFIG_HOME", "").strip()
    base = Path(cfg_home) if (cfg_home and os.path.isabs(cfg_home)) else (Path.home() / ".config")
    return base / "wireplumber" / "wireplumber.conf.d"


def read_ldac_quality_from_config(conf_dir: Path | None = None) -> str:
    """Read configured `bluez5.a2dp.ldac.quality` from WirePlumber drop-in configs."""
    d = conf_dir or wireplumber_conf_dir()
    if not d.exists():
        return "auto"
    found = ""
    for f in sorted(d.glob("*.conf")):
        try:
            txt = f.read_text(encoding="utf-8")
        except OSError:
            continue
        for m in re.finditer(r'bluez5\.a2dp\.ldac\.quality\s*=\s*"([^"]+)"', txt):
            found = m.group(1)
    return normalize_ldac_quality(found) if found else "auto"


def write_ldac_quality_to_config(quality: str, conf_dir: Path | None = None) -> Path:
    """Safely persist `bluez5.a2dp.ldac.quality` in `~/.config/wireplumber/wireplumber.conf.d/`."""
    q = normalize_ldac_quality(quality)
    d = conf_dir or wireplumber_conf_dir()
    d.mkdir(parents=True, exist_ok=True)

    # Prefer updating the highest-priority existing file that already configures bluez5.a2dp.ldac.quality
    target_file: Path | None = None
    pat = re.compile(r'(bluez5\.a2dp\.ldac\.quality\s*=\s*")[^"]+(")')
    for f in sorted(d.glob("*.conf")):
        try:
            txt = f.read_text(encoding="utf-8")
        except OSError:
            continue
        if pat.search(txt):
            target_file = f

    if target_file is not None:
        old_txt = target_file.read_text(encoding="utf-8")
        new_txt = pat.sub(rf'\g<1>{q}\g<2>', old_txt)
        tmp = target_file.with_suffix(".conf.tmp")
        tmp.write_text(new_txt, encoding="utf-8")
        tmp.replace(target_file)
        return target_file

    target_file = d / "90-reypanel-ldac.conf"
    content = (
        "# Managed by ReyPanel — Bluetooth LDAC bitrate quality\n"
        "monitor.bluez.rules = [\n"
        "  {\n"
        "    matches = [\n"
        "      {\n"
        '        device.name = "~bluez_card.*"\n'
        "      }\n"
        "    ]\n"
        "    actions = {\n"
        "      update-props = {\n"
        f'        bluez5.a2dp.ldac.quality = "{q}"\n'
        "      }\n"
        "    }\n"
        "  }\n"
        "]\n"
    )
    tmp = target_file.with_suffix(".conf.tmp")
    tmp.write_text(content, encoding="utf-8")
    tmp.replace(target_file)
    return target_file


class AudioBackend:
    """Controls PipeWire/PulseAudio volume, sinks, dynamic Bluetooth codecs, LDAC quality, and hardware sample rates."""

    def __init__(self) -> None:
        self._sub_task: asyncio.Task[None] | None = None
        self._sub_proc: asyncio.subprocess.Process | None = None
        self._last_bt_peripherals: list[dict[str, Any]] = []

    def start_event_watcher(
        self,
        on_change: Callable[[], Awaitable[None]],
        on_volume_change: Callable[[dict[str, Any]], Awaitable[None]] | None = None,
    ) -> None:
        """Subscribe to PipeWire/PulseAudio events with fast non-cancelling throttle for instant volume HUD feedback."""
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

                full_pending = False
                vol_pending = False
                worker_task: asyncio.Task[None] | None = None

                async def _drain_updates() -> None:
                    nonlocal full_pending, vol_pending
                    while vol_pending or full_pending:
                        do_full = full_pending
                        do_vol = vol_pending
                        full_pending = False
                        vol_pending = False
                        try:
                            if do_vol and on_volume_change is not None and not do_full:
                                quick = await self.get_quick_volume()
                                if quick is not None:
                                    await on_volume_change(quick)
                            else:
                                await on_change()
                        except Exception:
                            pass
                        await asyncio.sleep(0.04)

                while True:
                    line = await self._sub_proc.stdout.readline()
                    if not line:
                        break
                    txt = line.decode("utf-8", errors="ignore")
                    is_sink_vol = "on sink #" in txt
                    is_full_ev = any(k in txt for k in ("on card #", "on server", "on source #")) or (
                        "on sink #" in txt and ("'new'" in txt or "'remove'" in txt)
                    )
                    if not is_sink_vol and not is_full_ev:
                        continue
                    if is_full_ev:
                        full_pending = True
                    if is_sink_vol:
                        vol_pending = True
                    if worker_task is None or worker_task.done():
                        worker_task = asyncio.create_task(_drain_updates())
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

    async def get_quick_volume(self) -> dict[str, Any] | None:
        """Ultra-fast (<20ms) volume + mute snapshot for instantaneous Dynamic Island HUD updates."""
        if not shutil.which("pactl"):
            return None
        (rc_v, out_v, _), (rc_m, out_m, _) = await asyncio.gather(
            run_cmd_async(["pactl", "get-sink-volume", "@DEFAULT_SINK@"], timeout=1.2),
            run_cmd_async(["pactl", "get-sink-mute", "@DEFAULT_SINK@"], timeout=1.2),
        )
        if rc_v != 0:
            return None
        m_vol = re.search(r"(\d+)%", out_v)
        if not m_vol:
            return None
        vol = max(0, min(150, int(m_vol.group(1))))
        muted = rc_m == 0 and ("yes" in out_m.lower() or "evet" in out_m.lower())
        return {"volume": vol, "muted": muted}

    async def _inspect_pipewire_bluez(self, mac_u: str, card_name: str = "") -> dict[str, Any]:
        """Inspect live PipeWire objects via `pw-dump` for ground-truth BlueZ codec, rate, and LDAC quality."""
        empty = {"liveCodec": "", "internalRate": 0, "ldacQuality": "", "enumProfiles": []}
        if not shutil.which("pw-dump"):
            return empty
        rc, out, _ = await run_cmd_async(["pw-dump"], timeout=2.0)
        if rc != 0 or not out.strip():
            return empty
        try:
            objs = json.loads(out)
        except Exception:
            return empty

        mac_colon = mac_u.replace("_", ":").upper() if mac_u else ""
        live_codec = ""
        internal_rate = 0
        ldac_quality = ""
        enum_profiles: list[dict[str, Any]] = []

        for obj in objs:
            info = obj.get("info")
            if not isinstance(info, dict):
                continue
            props = info.get("props")
            if not isinstance(props, dict):
                continue
            obj_type = str(obj.get("type") or "")
            dev_name = str(props.get("device.name") or "")
            node_name = str(props.get("node.name") or "")
            addr = str(props.get("api.bluez5.address") or "").upper()

            # Match BlueZ Device (card)
            if obj_type == "PipeWire:Interface:Device" and dev_name.startswith("bluez_card."):
                if (card_name and dev_name == card_name) or (mac_u and mac_u in dev_name.upper()) or (mac_colon and addr == mac_colon):
                    if props.get("bluez5.a2dp.ldac.quality"):
                        ldac_quality = normalize_ldac_quality(str(props["bluez5.a2dp.ldac.quality"]))
                    params = info.get("params") or {}
                    if isinstance(params.get("EnumProfile"), list):
                        enum_profiles = params["EnumProfile"]

            # Match active internal A2DP sink node (carries exact `api.bluez5.codec` & real transport `Format.rate`)
            if obj_type == "PipeWire:Interface:Node" and props.get("api.bluez5.codec"):
                if (mac_colon and addr == mac_colon) or (mac_u and mac_u in node_name.upper()):
                    media_cls = str(props.get("media.class") or "")
                    if "Sink" in media_cls or str(props.get("factory.name") or "").endswith(".sink"):
                        live_codec = str(props.get("api.bluez5.codec") or "")
                        params = info.get("params") or {}
                        fmts = params.get("Format")
                        if isinstance(fmts, list) and fmts:
                            r = fmts[0].get("rate")
                            if isinstance(r, int) and r > 0:
                                internal_rate = r

        return {
            "liveCodec": live_codec,
            "internalRate": internal_rate,
            "ldacQuality": ldac_quality,
            "enumProfiles": enum_profiles,
        }

    async def get_info(self, bt_peripherals: list[dict[str, Any]] | None = None) -> dict[str, Any]:
        if bt_peripherals is not None:
            self._last_bt_peripherals = bt_peripherals
        periphs = bt_peripherals if bt_peripherals is not None else self._last_bt_peripherals
        if shutil.which("pactl"):
            return await self._get_info_pactl(periphs)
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
            "activeCodecKey": "",
            "codecs": [],
            "ldacActive": False,
            "ldacSupported": False,
            "ldacQuality": "auto",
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
        sink_codec_prop = ""

        rc, sinks_out, _ = await run_cmd_async(["pactl", "list", "sinks"], timeout=2.5)
        if rc == 0:
            for blk in re.split(r"(?=(?:Sink|Alıcı)\s+#\d+)", sinks_out):
                if default_sink and re.search(rf"(?:Name|Adı|Ad):\s*{re.escape(default_sink)}(?:\s|$)", blk):
                    m_desc = re.search(r"(?:Description|Açıklama):\s*(.+)", blk)
                    if m_desc:
                        sink_desc = m_desc.group(1).strip()
                    m_spec = re.search(r"(?:Sample Specification|Örnek Belirtimi):\s*(\S+)\s+\S+\s+(\d+)Hz", blk)
                    if m_spec:
                        sample_fmt = m_spec.group(1)
                        actual_rate = int(m_spec.group(2))
                    m_mute = re.search(r"(?:Mute|Sessiz):\s*(\w+)", blk)
                    if m_mute:
                        muted = m_mute.group(1).lower() in ("yes", "evet")
                    m_vol = re.search(r"(?:Volume|Ses Düzeyi):.*?(\d+)%", blk)
                    if m_vol:
                        volume_pct = max(0, min(150, int(m_vol.group(1))))
                    m_sc = re.search(r'api\.bluez5\.codec\s*=\s*"([^"]+)"', blk)
                    if m_sc:
                        sink_codec_prop = m_sc.group(1).strip()
                    break

        force_rate = 0
        clock_rate = 0
        allowed_rates = [48000]
        if shutil.which("pw-metadata"):
            rc, meta_out, _ = await run_cmd_async(["pw-metadata", "-n", "settings"], timeout=2.0)
            if rc == 0:
                m_fr = re.search(r"key:'clock\.force-rate'\s+value:'(\d+)'", meta_out)
                if m_fr:
                    force_rate = int(m_fr.group(1))
                m_cr = re.search(r"key:'clock\.rate'\s+value:'(\d+)'", meta_out)
                if m_cr:
                    clock_rate = int(m_cr.group(1))
                m_ar = re.search(r"key:'clock\.allowed-rates'\s+value:'\[([^\]]+)\]'", meta_out)
                if m_ar:
                    allowed_rates = [int(x) for x in re.findall(r"\d+", m_ar.group(1))]

        card_name = ""
        active_profile = ""
        active_codec_label = ""
        active_codec_key = ""
        codecs: list[dict[str, Any]] = []
        ldac_quality = read_ldac_quality_from_config()

        internal_rate = 0
        if is_bt:
            mac_u = extract_mac_underscore(default_sink)
            pw_info, cards_res = await asyncio.gather(
                self._inspect_pipewire_bluez(mac_u),
                run_cmd_async(["pactl", "list", "cards"], timeout=2.5),
            )
            live_codec = pw_info.get("liveCodec") or sink_codec_prop
            if pw_info.get("ldacQuality"):
                ldac_quality = pw_info["ldacQuality"]
            internal_rate = int(pw_info.get("internalRate") or 0)

            rc_c, cards_out, _ = cards_res
            if rc_c == 0:
                matched_blk = ""
                fallback_blk = ""
                for blk in re.split(r"(?=(?:Card|Kart)\s+#\d+)", cards_out):
                    if "bluez_card." not in blk:
                        continue
                    if not fallback_blk:
                        fallback_blk = blk
                    if mac_u and mac_u in blk.upper():
                        matched_blk = blk
                        break
                target_blk = matched_blk or fallback_blk
                if target_blk:
                    card_name, active_profile, codecs, active_codec_label, active_codec_key = parse_bluez_card_profiles(
                        target_blk,
                        live_codec=live_codec,
                        enum_profiles=pw_info.get("enumProfiles"),
                    )

            # Final fallback if card parsing didn't yield a codec label
            if not active_codec_label and live_codec:
                active_codec_key = normalize_codec_key(live_codec)
                active_codec_label = codec_display(active_codec_key)[0]

        ldac_supported = any(c.get("codecKey") == "ldac" for c in codecs)
        ldac_active = active_codec_key == "ldac"

        # Prefer real PipeWire internal transport rate; when LDAC has an explicit force_rate and internalRate is idle (0), reflect force_rate
        if internal_rate > 0:
            actual_rate = internal_rate
        elif is_bt and ldac_active and force_rate in (44100, 48000, 88200, 96000):
            actual_rate = force_rate
        elif not is_bt and clock_rate > 0 and actual_rate <= 0:
            actual_rate = clock_rate

        if is_bt:
            bt_candidates = [44100, 48000, 96000]
            if ldac_active or ldac_supported or (96000 in allowed_rates):
                effective_rates = [r for r in bt_candidates if r in allowed_rates]
                if 96000 not in effective_rates and (ldac_active or ldac_supported):
                    effective_rates.append(96000)
                if not effective_rates:
                    effective_rates = [44100, 48000, 96000]
            else:
                effective_rates = [r for r in (44100, 48000) if r in allowed_rates] or [44100, 48000]
        else:
            cand = [44100, 48000, 96000, 192000]
            effective_rates = [r for r in cand if r in allowed_rates] or [actual_rate]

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
            "activeCodecKey": active_codec_key,
            "codecs": codecs,
            "ldacActive": ldac_active,
            "ldacSupported": ldac_supported,
            "ldacQuality": ldac_quality,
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
                vol = max(0, min(150, round(float(m.group(1)) * 100)))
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
            "activeCodecKey": "",
            "codecs": [],
            "ldacActive": False,
            "ldacSupported": False,
            "ldacQuality": "auto",
            "actualRate": 48000,
            "forceRate": 0,
            "rates": [48000],
            "sampleFormat": "",
            "headsetBattery": None,
        }

    async def set_volume(self, percent: int) -> dict[str, Any]:
        pct = max(0, min(150, int(round(float(percent)))))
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
            return rc == 0 and ("yes" in out.lower() or "evet" in out.lower())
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

    async def set_bt_codec(self, card_name: str, profile_id: str, codec_key: str = "") -> dict[str, Any]:
        """Explicitly switch Bluetooth A2DP profile ONLY when requested by user.

        Dynamically resolves the real profile ID (token before ':') from `LC_ALL=C pactl list cards`
        so LDAC mapped to bare `a2dp-sink` (instead of `a2dp-sink-ldac`), SBC-XQ (`a2dp-sink-sbc_xq`),
        and SBC (`a2dp-sink-sbc`) always target the exact profile advertised by the card.
        """
        if not shutil.which("pactl") or (not profile_id and not codec_key):
            return {"ok": False, "switched": False}

        rc_cards, cards_out, _ = await run_cmd_async(["pactl", "list", "cards"], timeout=2.5)
        resolved_card, resolved_profile, desired_key = resolve_bluez_profile_for_codec(
            cards_out if rc_cards == 0 else "",
            target_card=card_name,
            requested_profile=profile_id,
            requested_codec=codec_key,
        )
        if not resolved_card or not resolved_profile:
            return {"ok": False, "switched": False}

        rc, _, err_out = await run_cmd_async(
            ["pactl", "set-card-profile", resolved_card, resolved_profile],
            timeout=4.0,
        )
        # If LDAC was requested via a specific name (e.g. a2dp-sink-ldac) and failed, retry bare `a2dp-sink`
        if rc != 0 and desired_key == "ldac" and resolved_profile != "a2dp-sink":
            rc2, _, err_out2 = await run_cmd_async(
                ["pactl", "set-card-profile", resolved_card, "a2dp-sink"],
                timeout=4.0,
            )
            if rc2 == 0:
                rc = 0
                resolved_profile = "a2dp-sink"
                err_out = ""
            elif err_out2:
                err_out = err_out2

        await asyncio.sleep(0.75)
        info = await self.get_info()
        switched = (rc == 0) and (
            (not desired_key)
            or (info.get("activeCodecKey") == desired_key)
            or (info.get("activeProfile") == resolved_profile)
        )
        info["ok"] = bool(switched)
        info["switched"] = bool(switched)
        info["requestedProfile"] = resolved_profile
        info["requestedCodec"] = codec_display(desired_key)[0] if desired_key else resolved_profile
        if not switched:
            info["switchError"] = (err_out or "").strip() or "profile_rejected"
        return info

    async def set_ldac_quality(self, quality: str, card_name: str = "") -> dict[str, Any]:
        """Update WirePlumber `bluez5.a2dp.ldac.quality` ('auto' | 'sq' | 'hq') and apply cleanly while preserving LDAC."""
        q = normalize_ldac_quality(quality)
        if q not in VALID_LDAC_QUALITIES:
            return {"ok": False, "error": "invalid_ldac_quality"}

        # Snapshot current LDAC profile before reload so we can preserve LDAC (never reset to sbc_xq)
        before = await self.get_info()
        target_card = card_name or str(before.get("cardName") or "")
        ldac_profile_id = ""
        for c in before.get("codecs") or []:
            if c.get("codecKey") == "ldac":
                ldac_profile_id = str(c.get("id") or "")
                break
        was_ldac = bool(before.get("ldacActive"))

        try:
            conf_path = write_ldac_quality_to_config(q)
        except OSError as exc:
            return {"ok": False, "error": str(exc)}

        # Reload WirePlumber user service (keeps PipeWire + audio clients alive while reloading bluez5 rules)
        reloaded = False
        if shutil.which("systemctl"):
            rc_act, _, _ = await run_cmd_async(["systemctl", "--user", "is-active", "wireplumber.service"], timeout=2.0)
            if rc_act == 0:
                rc_rst, _, _ = await run_cmd_async(["systemctl", "--user", "restart", "wireplumber.service"], timeout=6.0)
                reloaded = rc_rst == 0

        if reloaded and target_card:
            # Wait briefly for BlueZ card to re-register under WirePlumber
            for _ in range(10):
                await asyncio.sleep(0.3)
                probe = await self.get_info()
                if probe.get("cardName"):
                    # If user was on LDAC and WirePlumber didn't restore LDAC, re-select LDAC profile explicitly
                    if was_ldac and not probe.get("ldacActive"):
                        next_ldac = next(
                            (str(c.get("id") or "") for c in (probe.get("codecs") or []) if c.get("codecKey") == "ldac"),
                            ldac_profile_id,
                        )
                        if next_ldac and shutil.which("pactl"):
                            await run_cmd_async(
                                ["pactl", "set-card-profile", str(probe["cardName"]), next_ldac],
                                timeout=4.0,
                            )
                            await asyncio.sleep(0.6)
                    break

        info = await self.get_info()
        info["ldacQuality"] = q
        info["configFile"] = str(conf_path)
        info["ok"] = True
        return info

    async def set_sample_rate(self, rate_hz: int) -> dict[str, Any]:
        """Update ONLY PipeWire `clock.force-rate` (0=Auto, 44100, 48000, 96000...). NEVER alters Bluetooth card profiles."""
        rate = int(rate_hz)
        if rate not in (0, 44100, 48000, 88200, 96000, 176400, 192000) or not shutil.which("pw-metadata"):
            return {"ok": False}
        rc, _, _ = await run_cmd_async(
            ["pw-metadata", "-n", "settings", "0", "clock.force-rate", str(rate)],
            timeout=2.5,
        )
        await asyncio.sleep(0.25)
        info = await self.get_info()
        info["ok"] = rc == 0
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
            for blk in re.split(r"(?=(?:Sink|Alıcı)\s+#\d+)", sinks_out):
                m_name = re.search(r"(?:Name|Adı|Ad):\s*(\S+)", blk)
                if not m_name:
                    continue
                name = m_name.group(1).strip()
                m_desc = re.search(r"(?:Description|Açıklama):\s*(.+)", blk)
                m_mute = re.search(r"(?:Mute|Sessiz):\s*(\w+)", blk)
                m_vol = re.search(r"(?:Volume|Ses Düzeyi):.*?(\d+)%", blk)
                sinks.append(
                    {
                        "name": name,
                        "desc": m_desc.group(1).strip() if m_desc else name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 0,
                        "muted": bool(m_mute and m_mute.group(1).lower() in ("yes", "evet")),
                        "isDefault": name == default_sink,
                        "isBluetooth": name.startswith("bluez_output."),
                    }
                )

        sources: list[dict[str, Any]] = []
        rc_src, src_out, _ = await run_cmd_async(["pactl", "list", "sources"], timeout=2.5)
        if rc_src == 0:
            for blk in re.split(r"(?=(?:Source|Kaynak)\s+#\d+)", src_out):
                m_name = re.search(r"(?:Name|Adı|Ad):\s*(\S+)", blk)
                if not m_name:
                    continue
                name = m_name.group(1).strip()
                if name.endswith(".monitor"):
                    continue
                m_desc = re.search(r"(?:Description|Açıklama):\s*(.+)", blk)
                m_mute = re.search(r"(?:Mute|Sessiz):\s*(\w+)", blk)
                m_vol = re.search(r"(?:Volume|Ses Düzeyi):.*?(\d+)%", blk)
                sources.append(
                    {
                        "name": name,
                        "desc": m_desc.group(1).strip() if m_desc else name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 0,
                        "muted": bool(m_mute and m_mute.group(1).lower() in ("yes", "evet")),
                        "isDefault": name == default_src,
                    }
                )

        streams: list[dict[str, Any]] = []
        rc_si, si_out, _ = await run_cmd_async(["pactl", "list", "sink-inputs"], timeout=2.5)
        if rc_si == 0:
            for blk in re.split(r"(?=(?:Sink Input|Alıcı Girişi)\s+#\d+)", si_out):
                m_id = re.search(r"(?:Sink Input|Alıcı Girişi)\s+#(\d+)", blk)
                if not m_id:
                    continue
                sid = int(m_id.group(1))
                m_app = re.search(r'application\.name\s*=\s*"([^"]+)"', blk)
                m_media = re.search(r'media\.name\s*=\s*"([^"]+)"', blk)
                m_mute = re.search(r"(?:Mute|Sessiz):\s*(\w+)", blk)
                m_vol = re.search(r"(?:Volume|Ses Düzeyi):.*?(\d+)%", blk)
                app_name = m_app.group(1).strip() if m_app else f"App #{sid}"
                media_name = m_media.group(1).strip() if m_media else ""
                streams.append(
                    {
                        "id": sid,
                        "appName": app_name,
                        "mediaName": media_name,
                        "volume": max(0, min(150, int(m_vol.group(1)))) if m_vol else 100,
                        "muted": bool(m_mute and m_mute.group(1).lower() in ("yes", "evet")),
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
