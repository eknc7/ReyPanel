# SPDX-License-Identifier: MIT
"""Strict opt-in Lyrics (LRCLIB), system-language detection & translation (LibreTranslate / MyMemory), and track duration lookup."""

from __future__ import annotations

import asyncio
import html
import json
import locale
import os
import re
import time
import urllib.parse
import urllib.request
from typing import Any

from reypanel.core.config import ConfigManager
from reypanel.core.xdg import XdgPaths

USER_AGENT = "ReyPanel/0.1.0 (https://github.com/reypanel/reypanel)"

_STOPWORDS: dict[str, set[str]] = {
    "en": {"the", "and", "you", "that", "this", "with", "for", "are", "have", "not", "your", "from", "all", "just", "love", "know", "like", "when", "will", "into", "don", "can"},
    "tr": {"bir", "ve", "bu", "ben", "sen", "için", "icin", "değil", "degil", "gibi", "ama", "çok", "cok", "var", "yok", "beni", "seni", "bana", "sana", "her", "kadar", "nasıl", "nasil", "artık", "artik"},
    "de": {"und", "ich", "nicht", "die", "der", "das", "ist", "ein", "eine", "mit", "für", "fur", "dich", "mich", "wir", "aber", "auch", "wie", "wenn", "noch", "mein", "dein"},
    "fr": {"les", "des", "est", "que", "qui", "pas", "dans", "pour", "avec", "tout", "mais", "comme", "mon", "ton", "moi", "toi", "une", "sur", "nous", "vous", "plus", "sans"},
    "es": {"que", "los", "las", "por", "para", "con", "una", "como", "pero", "más", "mas", "todo", "esta", "este", "cuando", "eres", "solo", "sin", "donde", "porque", "quiero", "vida"},
    "pt": {"que", "não", "nao", "com", "uma", "para", "por", "mais", "como", "mas", "você", "voce", "tudo", "meu", "seu", "quando", "sem", "aqui", "agora", "vida", "amor"},
    "it": {"che", "non", "per", "una", "con", "come", "sono", "tutto", "mais", "più", "piu", "quando", "questo", "questa", "senza", "sempre", "ancora", "vita", "amore", "cuore"},
    "nl": {"het", "een", "van", "dat", "niet", "met", "voor", "zijn", "maar", "ook", "nog", "als", "dan", "mijn", "jouw", "waar", "alles", "leven"},
    "pl": {"nie", "się", "sie", "jak", "jest", "tak", "czy", "dla", "ale", "już", "juz", "tylko", "mnie", "tobie", "przez", "kiedy", "wszystko", "może"},
}


def detect_system_language() -> str:
    """Resolve the active OS system language as a 2-letter ISO 639-1 code."""
    for env_key in ("LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"):
        raw = (os.environ.get(env_key) or "").strip()
        if not raw:
            continue
        first = raw.split(":")[0].strip().lower()
        code = re.split(r"[_.\-@]", first)[0]
        if code and code not in ("c", "posix"):
            return code[:2]
    try:
        loc_name = locale.getlocale()[0] or ""
        if loc_name:
            code = re.split(r"[_.\-@]", loc_name.lower())[0]
            if code and code not in ("c", "posix"):
                return code[:2]
    except Exception:
        pass
    return "en"


def detect_text_language(text: str) -> str:
    """Lightweight, zero-dependency script + diacritic + stopword language detector."""
    sample = (text or "").strip()
    if not sample:
        return "en"

    # 1. Non-Latin script detection (fast & deterministic)
    hiragana_katakana = sum(1 for c in sample if "\u3040" <= c <= "\u30ff")
    hangul = sum(1 for c in sample if "\uac00" <= c <= "\ud7af" or "\u1100" <= c <= "\u11ff")
    cjk = sum(1 for c in sample if "\u4e00" <= c <= "\u9fff")
    cyrillic = sum(1 for c in sample if "\u0400" <= c <= "\u04ff")
    arabic = sum(1 for c in sample if "\u0600" <= c <= "\u06ff")
    greek = sum(1 for c in sample if "\u0370" <= c <= "\u03ff")
    hebrew = sum(1 for c in sample if "\u0590" <= c <= "\u05ff")

    if hiragana_katakana >= 3:
        return "ja"
    if hangul >= 3:
        return "ko"
    if cjk >= 4:
        return "zh"
    if cyrillic >= 4:
        return "ru"
    if arabic >= 4:
        return "ar"
    if greek >= 4:
        return "el"
    if hebrew >= 4:
        return "he"

    # 2. Latin-script diacritic & stopword scoring
    low = sample.lower()
    scores: dict[str, float] = {lang: 0.0 for lang in _STOPWORDS}

    # Distinctive diacritics
    if any(ch in low for ch in "ğışİ"):
        scores["tr"] += 4.5
    if "ç" in low or "ö" in low or "ü" in low:
        scores["tr"] += 1.2
    if "ß" in low or "ä" in low:
        scores["de"] += 3.5
    if "ö" in low or "ü" in low:
        scores["de"] += 0.8
    if "ñ" in low or "¿" in low or "¡" in low:
        scores["es"] += 4.5
    if "ã" in low or "õ" in low:
        scores["pt"] += 4.5
    if "ł" in low or "ą" in low or "ę" in low or "ż" in low or "ź" in low:
        scores["pl"] += 4.5
    if "é" in low or "è" in low or "ê" in low or "à" in low or "ù" in low or "œ" in low:
        scores["fr"] += 1.2
        scores["it"] += 0.6

    words = re.findall(r"[a-zA-Zçğıöşüäößñáéíóúâêîôûàèìòùãõłężźćńś]+", low)
    for w in words:
        for lang, sw in _STOPWORDS.items():
            if w in sw:
                scores[lang] += 1.0

    best_lang = max(scores, key=lambda k: scores[k])
    if scores[best_lang] < 1.5:
        return "en"
    return best_lang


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


def _http_get_json(url: str, timeout: float = 5.0) -> Any:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _http_post_json(url: str, payload: dict[str, Any], timeout: float = 7.0) -> Any:
    body = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={"User-Agent": USER_AGENT, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _mymemory_translate_chunk(text: str, src_lang: str, target_lang: str) -> str:
    """Translate a <=450-char text chunk via the documented public MyMemory HTTPS API."""
    params = urllib.parse.urlencode({"q": text, "langpair": f"{src_lang}|{target_lang}"})
    url = f"https://api.mymemory.translated.net/get?{params}"
    data = _http_get_json(url, timeout=6.5)
    if not isinstance(data, dict):
        return ""
    status = int(data.get("responseStatus") or 200)
    if status >= 400:
        raise RuntimeError(str(data.get("responseDetails") or f"HTTP {status}"))
    rd = data.get("responseData")
    if isinstance(rd, dict) and rd.get("translatedText"):
        return html.unescape(str(rd["translatedText"]))
    return ""


def _mymemory_translate_lines(raw_lines: list[str], src_lang: str, target_lang: str) -> list[str]:
    """Batch-translate lyric lines cleanly while preserving 1-to-1 line alignment."""
    sep = " ⟪¶⟫ "
    sep_pat = re.compile(r"\s*⟪\s*¶\s*⟫\s*")
    out: list[str] = [""] * len(raw_lines)

    # Deduplicate identical lines (choruses!) to drastically reduce network calls
    unique_texts: list[str] = []
    index_by_text: dict[str, list[int]] = {}
    for idx, ln in enumerate(raw_lines):
        clean = ln.strip()
        if not clean:
            continue
        if clean not in index_by_text:
            index_by_text[clean] = []
            unique_texts.append(clean)
        index_by_text[clean].append(idx)

    # Pack unique lines into <= 420-char batches
    batches: list[list[str]] = []
    cur: list[str] = []
    cur_len = 0
    for txt in unique_texts:
        add_len = len(txt) + (len(sep) if cur else 0)
        if cur and (cur_len + add_len > 420 or len(cur) >= 8):
            batches.append(cur)
            cur = [txt]
            cur_len = len(txt)
        else:
            cur.append(txt)
            cur_len += add_len
    if cur:
        batches.append(cur)

    translated_map: dict[str, str] = {}
    for batch in batches:
        joined = sep.join(batch)
        tr_joined = _mymemory_translate_chunk(joined, src_lang, target_lang)
        parts = [p.strip() for p in sep_pat.split(tr_joined)]
        if len(parts) == len(batch):
            for orig, tr in zip(batch, parts):
                translated_map[orig] = tr
        else:
            # Fallback to line-by-line if a separator was altered in translation
            for orig in batch:
                try:
                    translated_map[orig] = _mymemory_translate_chunk(orig, src_lang, target_lang).strip()
                except Exception:
                    translated_map[orig] = ""

    for orig, indices in index_by_text.items():
        tr_val = translated_map.get(orig, "")
        for idx in indices:
            out[idx] = tr_val
    return out


class LyricsBackend:
    """Offline by default; zero outbound calls unless explicitly opted-in via config.toml."""

    def __init__(self, config: ConfigManager, paths: XdgPaths) -> None:
        self.config = config
        self.paths = paths

    def resolve_target_language(self, requested: str = "") -> str:
        raw = (requested or "").strip().lower()
        if raw and raw != "auto":
            return re.split(r"[_.\-@]", raw)[0][:2]
        cfg_target = str(self.config.get("online", "lyrics_translation_target", "auto") or "auto").strip().lower()
        if cfg_target and cfg_target != "auto":
            return re.split(r"[_.\-@]", cfg_target)[0][:2]
        return detect_system_language()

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
            if not entry.get("srcLang") and entry.get("lines"):
                entry["srcLang"] = detect_text_language("\n".join(str(ln.get("text") or "") for ln in entry["lines"]))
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
        src_lang = prev_entry.get("srcLang") or (
            detect_text_language("\n".join(str(ln.get("text") or "") for ln in lines)) if lines else ""
        )
        entry = {
            "found": len(lines) > 0 or instrumental,
            "synced": synced,
            "instrumental": instrumental,
            "title": title_s,
            "artist": artist_s,
            "cacheKey": key,
            "lines": lines,
            "translations": prev_entry.get("translations", {}),
            "srcLang": src_lang,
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

    async def translate_lyrics(self, title: str, artist: str = "", target_lang: str = "auto") -> dict[str, Any]:
        """Translate synced lyrics into the OS system language (strict opt-in; LibreTranslate or MyMemory)."""
        if not bool(self.config.get("online", "lyrics_translation_enabled", False)):
            return {"ok": False, "offline": True, "translatedLines": []}

        resolved_target = self.resolve_target_language(target_lang)
        key = f"{title.strip().lower()}|{artist.strip().lower()}"
        cache = self._load_cache()
        entry = cache.get(key)
        if not entry or not entry.get("lines"):
            return {"ok": False, "error": "no_lyrics", "translatedLines": []}

        lines = entry["lines"]
        raw_lines = [str(ln.get("text") or "") for ln in lines]
        joined = "\n".join(raw_lines)
        src_lang = str(entry.get("srcLang") or "").strip().lower() or detect_text_language(joined)

        if src_lang == resolved_target:
            cache[key]["srcLang"] = src_lang
            self._save_cache(cache)
            return {
                "ok": True,
                "cacheKey": key,
                "srcLang": src_lang,
                "targetLang": resolved_target,
                "translatedLines": [],
                "alreadyTargetLang": True,
            }

        cached_tr = (entry.get("translations") or {}).get(resolved_target)
        if isinstance(cached_tr, list) and len(cached_tr) == len(lines) and any(s.strip() for s in cached_tr):
            return {
                "ok": True,
                "cacheKey": key,
                "srcLang": src_lang,
                "targetLang": resolved_target,
                "translatedLines": cached_tr,
                "alreadyTargetLang": False,
                "cached": True,
            }

        endpoint = str(self.config.get("online", "lyrics_translation_endpoint", "") or "").strip()
        try:
            if endpoint:
                resp = await asyncio.to_thread(
                    _http_post_json,
                    endpoint,
                    {"q": joined, "source": "auto", "target": resolved_target, "format": "text"},
                    8.0,
                )
                tr_text = str(resp.get("translatedText") or "")
                tr_lines = tr_text.splitlines()
                if len(tr_lines) < len(lines):
                    tr_lines.extend([""] * (len(lines) - len(tr_lines)))
                tr_lines = tr_lines[: len(lines)]
            else:
                tr_lines = await asyncio.to_thread(_mymemory_translate_lines, raw_lines, src_lang, resolved_target)

            if not any(s.strip() for s in tr_lines):
                return {"ok": False, "error": "empty_translation", "translatedLines": []}

            cache[key]["srcLang"] = src_lang
            cache[key].setdefault("translations", {})[resolved_target] = tr_lines
            self._save_cache(cache)
            return {
                "ok": True,
                "cacheKey": key,
                "srcLang": src_lang,
                "targetLang": resolved_target,
                "translatedLines": tr_lines,
                "alreadyTargetLang": False,
            }
        except Exception as exc:
            return {"ok": False, "error": str(exc), "translatedLines": []}

    async def translate_text(self, text: str, target_lang: str = "auto") -> dict[str, Any]:
        """Translate a snippet (e.g. from Clipboard) into the active system language (strict opt-in)."""
        if not bool(self.config.get("online", "lyrics_translation_enabled", False)):
            return {"ok": False, "offline": True, "translatedText": ""}

        clean = (text or "").strip()
        if not clean:
            return {"ok": False, "error": "empty_text", "translatedText": ""}

        resolved_target = self.resolve_target_language(target_lang)
        src_lang = detect_text_language(clean)
        if src_lang == resolved_target:
            return {
                "ok": True,
                "srcLang": src_lang,
                "targetLang": resolved_target,
                "translatedText": clean,
                "alreadyTargetLang": True,
            }

        endpoint = str(self.config.get("online", "lyrics_translation_endpoint", "") or "").strip()
        try:
            snippet = clean[:1200]
            if endpoint:
                resp = await asyncio.to_thread(
                    _http_post_json,
                    endpoint,
                    {"q": snippet, "source": "auto", "target": resolved_target, "format": "text"},
                    7.0,
                )
                tr_text = str(resp.get("translatedText") or "").strip()
            else:
                chunks = [snippet[i : i + 420] for i in range(0, len(snippet), 420)]
                tr_parts = []
                for ch in chunks:
                    tr_parts.append(await asyncio.to_thread(_mymemory_translate_chunk, ch, src_lang, resolved_target))
                tr_text = " ".join(p.strip() for p in tr_parts if p.strip())
            return {
                "ok": bool(tr_text),
                "srcLang": src_lang,
                "targetLang": resolved_target,
                "translatedText": tr_text,
                "alreadyTargetLang": False,
            }
        except Exception as exc:
            return {"ok": False, "error": str(exc), "translatedText": ""}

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
