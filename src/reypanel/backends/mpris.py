# SPDX-License-Identifier: MIT
"""Pure async D-Bus MPRIS2 backend (org.mpris.MediaPlayer2.*) using direct D-Bus calls (zero introspect quirks)."""

from __future__ import annotations

import colorsys
import os
import urllib.parse
from typing import Any

from dbus_fast import Message, MessageType

from .dbus_conn import DBusPool

MPRIS_PREFIX = "org.mpris.MediaPlayer2."
MPRIS_PATH = "/org/mpris/MediaPlayer2"

_ART_PALETTE_CACHE: dict[str, dict[str, str]] = {}


def _rgb_hex(r: float, g: float, b: float) -> str:
    return "#{:02x}{:02x}{:02x}".format(
        max(0, min(255, int(round(r * 255)))),
        max(0, min(255, int(round(g * 255)))),
        max(0, min(255, int(round(b * 255)))),
    )


def extract_art_palette(art_url: str) -> dict[str, str]:
    """Extract adaptive accent & rich dark glass surface colors from local album art (cached, <2ms)."""
    empty = {"artAccent": "", "artSurface": "", "artSurfaceAlt": ""}
    if not art_url or not art_url.startswith("file://"):
        return empty
    local_path = urllib.parse.unquote(urllib.parse.urlparse(art_url).path)
    if not local_path or not os.path.isfile(local_path):
        return empty
    try:
        cache_key = f"{local_path}:{os.path.getmtime(local_path):.3f}"
    except OSError:
        return empty
    if cache_key in _ART_PALETTE_CACHE:
        return _ART_PALETTE_CACHE[cache_key]

    try:
        from PIL import Image

        with Image.open(local_path) as im:
            small = im.convert("RGB").resize((36, 36), Image.Resampling.BILINEAR)
            pixels = list(small.getdata())
    except Exception:
        return empty

    # Bucket pixels across 24 hue sectors weighted by saturation & perceptual brightness
    bins_weight = [0.0] * 24
    bins_h = [0.0] * 24
    bins_s = [0.0] * 24
    bins_v = [0.0] * 24
    colorful_total = 0.0

    for r8, g8, b8 in pixels:
        r, g, b = r8 / 255.0, g8 / 255.0, b8 / 255.0
        h, s, v = colorsys.rgb_to_hsv(r, g, b)
        if v < 0.12 or (v > 0.96 and s < 0.06):
            continue
        if s >= 0.14:
            w = (s ** 1.35) * (0.35 + 0.65 * v)
            idx = int(h * 24) % 24
            bins_weight[idx] += w
            bins_h[idx] += h * w
            bins_s[idx] += s * w
            bins_v[idx] += v * w
            colorful_total += w

    if colorful_total > 4.0:
        best = max(range(24), key=lambda i: bins_weight[i])
        bw = bins_weight[best]
        dom_h = bins_h[best] / bw
        dom_s = bins_s[best] / bw
        dom_v = bins_v[best] / bw

        # Apple HIG / boring.notch rule: vibrant luminous accent (min brightness floor) on PURE pitch-black shell!
        # Never flood the shell with muddy yellow/brown; keep shell obsidian with only a whisper of ambient tint.
        acc_s = max(0.50, min(0.88, dom_s * 1.15))
        acc_v = max(0.88, min(0.98, max(dom_v, 0.90)))
        acc_rgb = colorsys.hsv_to_rgb(dom_h, acc_s, acc_v)

        surf_top = (0.0, 0.0, 0.0)
        surf_bot = (0.025, 0.027, 0.035)
    else:
        acc_rgb = (0.94, 0.95, 0.97)
        surf_top = (0.0, 0.0, 0.0)
        surf_bot = (0.025, 0.027, 0.035)

    palette = {
        "artAccent": _rgb_hex(*acc_rgb),
        "artSurface": _rgb_hex(*surf_top),
        "artSurfaceAlt": _rgb_hex(*surf_bot),
    }
    if len(_ART_PALETTE_CACHE) > 64:
        _ART_PALETTE_CACHE.clear()
    _ART_PALETTE_CACHE[cache_key] = palette
    return palette


def _unwrap(val: Any, default: Any = None) -> Any:
    if val is None:
        return default
    return val.value if hasattr(val, "value") else val


class MprisBackend:
    """Discovers and controls all active MPRIS2 media players (including Chromium/Brave) over session D-Bus."""

    def __init__(self, dbus: DBusPool) -> None:
        self.dbus = dbus
        self.active_player_id: str = ""

    async def _list_player_names(self) -> list[str]:
        bus = await self.dbus.session()
        if bus is None:
            return []
        try:
            reply = await bus.call(
                Message(
                    destination="org.freedesktop.DBus",
                    path="/org/freedesktop/DBus",
                    interface="org.freedesktop.DBus",
                    member="ListNames",
                )
            )
            if reply.message_type != MessageType.METHOD_RETURN or not reply.body:
                return []
            names = reply.body[0]
            return sorted(str(n) for n in names if str(n).startswith(MPRIS_PREFIX))
        except Exception:
            return []

    async def _get_all_props(self, bus: Any, bus_name: str, iface_name: str) -> dict[str, Any]:
        reply = await bus.call(
            Message(
                destination=bus_name,
                path=MPRIS_PATH,
                interface="org.freedesktop.DBus.Properties",
                member="GetAll",
                signature="s",
                body=[iface_name],
            )
        )
        if reply.message_type == MessageType.METHOD_RETURN and reply.body and isinstance(reply.body[0], dict):
            return reply.body[0]
        return {}

    async def _read_player(self, bus: Any, bus_name: str) -> dict[str, Any] | None:
        try:
            root_p = await self._get_all_props(bus, bus_name, "org.mpris.MediaPlayer2")
            play_p = await self._get_all_props(bus, bus_name, "org.mpris.MediaPlayer2.Player")
            if not play_p:
                return None

            fallback_id = bus_name.removeprefix(MPRIS_PREFIX).split(".")[0].capitalize()
            identity = str(_unwrap(root_p.get("Identity"), fallback_id) or fallback_id)
            status = str(_unwrap(play_p.get("PlaybackStatus"), "Stopped") or "Stopped")
            meta = _unwrap(play_p.get("Metadata"), {}) or {}
            if not isinstance(meta, dict):
                meta = {}

            title = str(_unwrap(meta.get("xesam:title"), "") or "")
            artists_raw = _unwrap(meta.get("xesam:artist"), [])
            if isinstance(artists_raw, (list, tuple)):
                artist = ", ".join(str(_unwrap(a, "")) for a in artists_raw if _unwrap(a, ""))
            else:
                artist = str(artists_raw or "")
            album = str(_unwrap(meta.get("xesam:album"), "") or "")
            art_url = str(_unwrap(meta.get("mpris:artUrl"), "") or "")
            track_id = str(_unwrap(meta.get("mpris:trackid"), "/org/mpris/MediaPlayer2/TrackList/NoTrack") or "")
            length_raw = int(_unwrap(meta.get("mpris:length"), 0) or 0)
            bogus_length = length_raw > 43_200_000_000 or length_raw < 0
            length_us = 0 if bogus_length else length_raw
            pos_raw = int(_unwrap(play_p.get("Position"), 0) or 0)
            pos_us = 0 if (pos_raw < 0 or pos_raw > 43_200_000_000) else pos_raw

            palette = extract_art_palette(art_url)
            return {
                "id": bus_name,
                "identity": identity,
                "isPlaying": status == "Playing",
                "playbackStatus": status,
                "title": title,
                "artist": artist,
                "album": album,
                "artUrl": art_url,
                "artAccent": palette["artAccent"],
                "artSurface": palette["artSurface"],
                "artSurfaceAlt": palette["artSurfaceAlt"],
                "trackId": track_id,
                "positionUs": pos_us,
                "lengthUs": length_us,
                "bogusLength": bogus_length,
                "canSeek": bool(_unwrap(play_p.get("CanSeek"), False)),
                "canPlay": bool(_unwrap(play_p.get("CanPlay"), True)),
                "canPause": bool(_unwrap(play_p.get("CanPause"), True)),
                "canGoNext": bool(_unwrap(play_p.get("CanGoNext"), True)),
                "canGoPrevious": bool(_unwrap(play_p.get("CanGoPrevious"), True)),
            }
        except Exception:
            return None

    async def get_state(self) -> dict[str, Any]:
        bus = await self.dbus.session()
        if bus is None:
            return self._empty_state()
        names = await self._list_player_names()
        players: list[dict[str, Any]] = []
        for n in names:
            info = await self._read_player(bus, n)
            if info:
                players.append(info)
        if not players:
            self.active_player_id = ""
            return self._empty_state()

        chosen = next((p for p in players if p["id"] == self.active_player_id), None)
        if chosen is None or (not chosen["isPlaying"] and any(p["isPlaying"] for p in players)):
            chosen = next((p for p in players if p["isPlaying"]), players[0])
            self.active_player_id = chosen["id"]

        out = dict(chosen)
        out["hasPlayer"] = bool(chosen["title"] or chosen["isPlaying"])
        out["activePlayerId"] = chosen["id"]
        out["players"] = [
            {"id": p["id"], "identity": p["identity"], "isPlaying": p["isPlaying"]} for p in players
        ]
        return out

    def _empty_state(self) -> dict[str, Any]:
        return {
            "hasPlayer": False,
            "isPlaying": False,
            "title": "",
            "artist": "",
            "album": "",
            "artUrl": "",
            "artAccent": "",
            "artSurface": "",
            "artSurfaceAlt": "",
            "identity": "",
            "trackId": "",
            "positionUs": 0,
            "lengthUs": 0,
            "bogusLength": False,
            "canSeek": False,
            "canPlay": False,
            "canPause": False,
            "canGoNext": False,
            "canGoPrevious": False,
            "players": [],
            "activePlayerId": "",
        }

    def select_player(self, player_id: str) -> None:
        self.active_player_id = player_id

    async def control(self, action: str, value: Any = None) -> dict[str, Any]:
        state = await self.get_state()
        pid = state.get("activePlayerId")
        bus = await self.dbus.session()
        if not pid or bus is None:
            return {"ok": False}
        try:
            if action == "play_pause":
                msg = Message(destination=pid, path=MPRIS_PATH, interface="org.mpris.MediaPlayer2.Player", member="PlayPause")
            elif action == "next":
                msg = Message(destination=pid, path=MPRIS_PATH, interface="org.mpris.MediaPlayer2.Player", member="Next")
            elif action == "previous":
                msg = Message(destination=pid, path=MPRIS_PATH, interface="org.mpris.MediaPlayer2.Player", member="Previous")
            elif action == "seek_us" and value is not None:
                track_id = state.get("trackId") or "/org/mpris/MediaPlayer2/TrackList/NoTrack"
                msg = Message(
                    destination=pid,
                    path=MPRIS_PATH,
                    interface="org.mpris.MediaPlayer2.Player",
                    member="SetPosition",
                    signature="ox",
                    body=[track_id, max(0, int(value))],
                )
            else:
                return {"ok": False}
            reply = await bus.call(msg)
            return {"ok": reply.message_type == MessageType.METHOD_RETURN}
        except Exception as exc:
            return {"ok": False, "error": str(exc)}
