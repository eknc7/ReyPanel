# SPDX-License-Identifier: MIT
"""Strict opt-in Lyrics (LRCLIB), user-configured LibreTranslate translation, and track duration lookup."""

from __future__ import annotations

import asyncio
import json
import re
import time
import urllib.parse
import urllib.request
from typing import Any

from reypanel.core.config import ConfigManager
from reypanel.core.xdg import XdgPaths

USER_AGENT = "ReyPanel/0.1.0 (https://github.com/reypanel/reypanel)"


def clean_music_text(s: str) -> str:
    s = re.sub(
        r"\s*[\(\[](?:official\s*(?:music\s*)?video|official\s*audio|lyrics?|remaster(?:ed)?(?:\s*\d+)?|audio|hd|hq|mv|explicit|clean|single\s*version|radio\s*edit)[\)\]]",
        "",
        s,
        flags=re.IGNORECASE,
    )
    s = re.sub(r"\s*(?:feat\.?|ft\.?|featuring)\s+.*$", "", s, flags=re.IGNORECASE)
    return re.sub(r"\s+", " ", s).strip()


def parse_lrc(lrc_text: str) -> list[dict[str, Any]]:
    lines: list[dict[str, Any]] = []
    ts_pat = re.compile(r"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]")
    for raw_line in (lrc_text or "").splitlines():
        matches = list(ts_pat.finditer(raw_line))
        if not matches:
            continue
        text = ts_pat.sub("", raw_line).strip()
        if not text:
            continue
        for m in matches:
            mins = int(m.group(1))
            secs = int(m.group(2))
            frac = m.group(3) or "0"
            ms = int(frac) * 100 if len(frac) == 1 else (int(frac) * 10 if len(frac) == 2 else int(frac[:3]))
            lines.append({"timeMs": (mins * 60 + secs) * 1000 + ms, "text": text})
    lines.sort(key=lambda x: x["timeMs"])
    return lines


def _http_get_json(url: str, timeout: float = 4.5) -> Any:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _http_post_json(url: str, payload: dict[str, Any], timeout: float = 6.0) -> Any:
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={"User-Agent": USER_AGENT, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


class LyricsBackend:
    """Offline by default; zero outbound calls unless explicitly opted-in via config.toml."""

    def __init__(self, config: ConfigManager, paths: XdgPaths) -> None:
        self.config = config
        self.paths = paths

    def _load_cache(self) -> dict[str, Any]:
        f = self.paths.lyrics_cache
        if f.exists():
            try:
                return json.loads(f.read_text(encoding="utf-8"))
            except Exception:
                pass
        return {}

    def _save_cache(self, cache: dict[str, Any]) -> None:
        if len(cache) > 80:
            keys = sorted(cache.keys(), key=lambda k: cache[k].get("ts", 0))
            for k in keys[:-60]:
                del cache[k]
        self.paths.ensure_writable_dirs()
        tmp = self.paths.lyrics_cache.with_suffix(".tmp")
        tmp.write_text(json.dumps(cache, ensure_ascii=False), encoding="utf-8")
        tmp.replace(self.paths.lyrics_cache)

    async def get_lyrics(self, title: str, artist: str = "", album: str = "", duration_sec: int = 0) -> dict[str, Any]:
        if not bool(self.config.get("online", "lyrics_enabled", False)):
            return {"found": False, "synced": False, "offline": True, "lines": [], "cacheKey": ""}

        title_s = (title or "").strip()
        artist_s = (artist or "").strip()
        album_s = (album or "").strip()
        if not title_s:
            return {"found": False, "synced": False, "lines": [], "cacheKey": ""}

        key = f"{title_s.lower()}|{artist_s.lower()}"
        cache = self._load_cache()
        if key in cache and cache[key].get("found") and int(cache[key].get("durationUs") or 0) > 0:
            entry = dict(cache[key])
            entry["ts"] = int(time.time())
            return entry

        chosen = await asyncio.to_thread(self._fetch_lrclib, title_s, artist_s, album_s, int(duration_sec or 0))
        if not chosen:
            if key in cache and cache[key].get("found"):
                return dict(cache[key])
            return {"found": False, "synced": False, "instrumental": False, "title": title_s, "artist": artist_s, "cacheKey": key, "lines": [], "translations": {}, "srcLang": "", "durationUs": 0}

        synced_raw = chosen.get("syncedLyrics") or ""
        plain_raw = chosen.get("plainLyrics") or ""
        instrumental = bool(chosen.get("instrumental"))
        lines = parse_lrc(synced_raw) if synced_raw else []
        synced = len(lines) > 0
        if not synced and plain_raw:
            lines = [{"timeMs": -1, "text": ln.strip()} for ln in plain_raw.splitlines() if ln.strip()]

        dur_raw = chosen.get("duration")
        duration_us = int(round(float(dur_raw) * 1_000_000)) if dur_raw and float(dur_raw) > 5 else 0
        if duration_us <= 0 and synced and lines:
            duration_us = int(lines[-1]["timeMs"] + 10_000) * 1000

        prev_entry = cache.get(key) if isinstance(cache.get(key), dict) else {}
        entry = {
            "found": len(lines) > 0 or instrumental,
            "synced": synced,
            "instrumental": instrumental,
            "title": title_s,
            "artist": artist_s,
            "cacheKey": key,
            "lines": lines,
            "translations": prev_entry.get("translations", {}),
            "srcLang": prev_entry.get("srcLang", ""),
            "offsetMs": int(prev_entry.get("offsetMs") or 0),
            "durationUs": duration_us,
            "ts": int(time.time()),
        }
        if entry["found"]:
            cache[key] = entry
            self._save_cache(cache)
        return entry

    def _fetch_lrclib(self, title_s: str, artist_s: str, album_s: str, dur: int) -> dict[str, Any] | None:
        chosen = None
        if artist_s:
            params: dict[str, str] = {"track_name": title_s, "artist_name": artist_s}
            if album_s:
                params["album_name"] = album_s
            if dur > 10:
                params["duration"] = str(dur)
            try:
                res = _http_get_json("https://lrclib.net/api/get?" + urllib.parse.urlencode(params))
                if isinstance(res, dict) and (res.get("syncedLyrics") or res.get("plainLyrics") or res.get("instrumental")):
                    chosen = res
            except Exception:
                pass

        if not chosen or not chosen.get("syncedLyrics"):
            clean_t = clean_music_text(title_s)
            clean_a = clean_music_text(artist_s)
            queries = [{"q": f"{clean_t} {clean_a}".strip()}]
            if artist_s:
                queries.insert(0, {"track_name": clean_t, "artist_name": clean_a})
            for qparams in queries:
                try:
                    items = _http_get_json("https://lrclib.net/api/search?" + urllib.parse.urlencode(qparams))
                    if not isinstance(items, list) or not items:
                        continue
                    items.sort(
                        key=lambda it: (
                            (100 if it.get("syncedLyrics") else (30 if it.get("plainLyrics") else 0))
                            + (40 if (dur > 10 and it.get("duration") and abs(float(it["duration"]) - dur) <= 3) else 0)
                        ),
                        reverse=True,
                    )
                    best = items[0]
                    if best.get("syncedLyrics") or (not chosen and (best.get("plainLyrics") or best.get("instrumental"))):
                        chosen = best
                        if chosen.get("syncedLyrics"):
                            break
                except Exception:
                    continue
        return chosen

    async def translate_lyrics(self, title: str, artist: str = "", target_lang: str = "en") -> dict[str, Any]:
        """Translate via user-configured LibreTranslate-compatible endpoint (strict opt-in; no unofficial Google API)."""
        if not bool(self.config.get("online", "lyrics_translation_enabled", False)):
            return {"ok": False, "offline": True, "translatedLines": []}
        endpoint = str(self.config.get("online", "lyrics_translation_endpoint", "") or "").strip()
        if not endpoint:
            return {"ok": False, "error": "no_translation_endpoint", "translatedLines": []}

        key = f"{title.strip().lower()}|{artist.strip().lower()}"
        cache = self._load_cache()
        entry = cache.get(key)
        if not entry or not entry.get("lines"):
            return {"ok": False, "translatedLines": []}

        cached_tr = (entry.get("translations") or {}).get(target_lang)
        if cached_tr is not None:
            return {"ok": True, "cacheKey": key, "translatedLines": cached_tr, "alreadyTargetLang": False}

        lines = entry["lines"]
        joined = "\n".join(str(ln.get("text") or "") for ln in lines)
        try:
            resp = await asyncio.to_thread(
                _http_post_json,
                endpoint,
                {"q": joined, "source": "auto", "target": target_lang, "format": "text"},
                8.0,
            )
            tr_text = str(resp.get("translatedText") or "")
            tr_lines = tr_text.splitlines()
            if len(tr_lines) < len(lines):
                tr_lines.extend([""] * (len(lines) - len(tr_lines)))
            tr_lines = tr_lines[: len(lines)]
            cache[key].setdefault("translations", {})[target_lang] = tr_lines
            self._save_cache(cache)
            return {"ok": True, "cacheKey": key, "translatedLines": tr_lines, "alreadyTargetLang": False}
        except Exception as exc:
            return {"ok": False, "error": str(exc), "translatedLines": []}

    def set_offset(self, title: str, artist: str = "", offset_ms: int = 0) -> dict[str, Any]:
        key = f"{title.strip().lower()}|{artist.strip().lower()}"
        off = max(-15000, min(15000, int(round(float(offset_ms)))))
        cache = self._load_cache()
        if key in cache:
            cache[key]["offsetMs"] = off
            cache[key]["ts"] = int(time.time())
            self._save_cache(cache)
        return {"ok": True, "cacheKey": key, "offsetMs": off}

    async def lookup_track_duration(self, title: str, artist: str = "") -> dict[str, Any]:
        if not bool(self.config.get("online", "track_duration_lookup", False)):
            return {"title": title, "durationUs": 0, "offline": True}
        key = f"{title.strip().lower()}|{artist.strip().lower()}"
        cache_f = self.paths.track_durations_cache
        cache: dict[str, int] = {}
        if cache_f.exists():
            try:
                cache = json.loads(cache_f.read_text(encoding="utf-8"))
            except Exception:
                cache = {}
        if key in cache:
            return {"title": title, "durationUs": cache[key], "cached": True}

        q = f"{title} {artist}".strip()
        if not q:
            return {"title": title, "durationUs": 0}
        try:
            url = f"https://itunes.apple.com/search?term={urllib.parse.quote(q)}&media=music&limit=3"
            raw = await asyncio.to_thread(_http_get_json, url, 3.5)
            results = raw.get("results", [])
            if results:
                chosen = next((r for r in results if r.get("trackName", "").strip().lower() == title.strip().lower()), results[0])
                ms = int(chosen.get("trackTimeMillis", 0))
                if ms > 10000:
                    us = ms * 1000
                    cache[key] = us
                    self.paths.ensure_writable_dirs()
                    cache_f.write_text(json.dumps(cache, ensure_ascii=False), encoding="utf-8")
                    return {"title": title, "durationUs": us}
        except Exception:
            pass
        return {"title": title, "durationUs": 0}
