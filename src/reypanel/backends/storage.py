# SPDX-License-Identifier: MIT
"""Persistent user data ($XDG_DATA_HOME), runtime state ($XDG_STATE_HOME), and mounted drives."""

from __future__ import annotations

import datetime
import json
import os
import re
import shutil
import time
import urllib.parse
from pathlib import Path
from typing import Any

from reypanel.core.xdg import XdgPaths


def parse_natural_reminder(raw: str, now: datetime.datetime | None = None) -> dict[str, str]:
    """Parse English & Turkish natural-language reminders (e.g. 'tea in 5 min', '5 dk sonra çay', 'tomorrow 10:00 dentist')."""
    text = raw.strip()
    base = now or datetime.datetime.now()
    if not text:
        return {"date": base.strftime("%Y-%m-%d"), "time": "", "text": "", "humanDate": "Today"}

    target = base
    cleaned = text
    explicit_time = False

    # 1. Relative English: "in 5 min", "in 2 hours", "in 30m", "in 1h"
    m_rel_en = re.search(r"\bin\s+(\d+)\s*(m|min|mins|minute|minutes|h|hr|hrs|hour|hours)\b", cleaned, re.IGNORECASE)
    # 2. Relative Turkish: "5 dk sonra", "2 saat sonra", "10 dakika sonra"
    m_rel_tr = re.search(r"\b(\d+)\s*(dk|dakika|sa|saat)\s+sonra\b", cleaned, re.IGNORECASE)

    if m_rel_en:
        qty = int(m_rel_en.group(1))
        unit = m_rel_en.group(2).lower()
        delta = datetime.timedelta(hours=qty) if unit.startswith("h") else datetime.timedelta(minutes=qty)
        target = base + delta
        cleaned = (cleaned[: m_rel_en.start()] + " " + cleaned[m_rel_en.end() :]).strip()
        explicit_time = True
    elif m_rel_tr:
        qty = int(m_rel_tr.group(1))
        unit = m_rel_tr.group(2).lower()
        delta = datetime.timedelta(hours=qty) if unit.startswith("sa") else datetime.timedelta(minutes=qty)
        target = base + delta
        cleaned = (cleaned[: m_rel_tr.start()] + " " + cleaned[m_rel_tr.end() :]).strip()
        explicit_time = True
    else:
        # Day keywords: tomorrow / yarın / today / bugün
        if re.search(r"\b(tomorrow|yarın|yarin)\b", cleaned, re.IGNORECASE):
            target = base + datetime.timedelta(days=1)
            cleaned = re.sub(r"\b(tomorrow|yarın|yarin)\b", "", cleaned, flags=re.IGNORECASE).strip()
        elif re.search(r"\b(today|bugün|bugun)\b", cleaned, re.IGNORECASE):
            cleaned = re.sub(r"\b(today|bugün|bugun)\b", "", cleaned, flags=re.IGNORECASE).strip()

        # Explicit HH:MM or HH.MM or 7pm / 7:30 pm
        m_hm = re.search(r"\b(\d{1,2})[:.](\d{2})\s*(am|pm)?\b", cleaned, re.IGNORECASE)
        m_ampm = re.search(r"\b(\d{1,2})\s*(am|pm)\b", cleaned, re.IGNORECASE) if not m_hm else None
        if m_hm:
            hh = int(m_hm.group(1))
            mm = int(m_hm.group(2))
            mer = (m_hm.group(3) or "").lower()
            if mer == "pm" and hh < 12:
                hh += 12
            elif mer == "am" and hh == 12:
                hh = 0
            if 0 <= hh <= 23 and 0 <= mm <= 59:
                target = target.replace(hour=hh, minute=mm, second=0, microsecond=0)
                cleaned = (cleaned[: m_hm.start()] + " " + cleaned[m_hm.end() :]).strip()
                explicit_time = True
        elif m_ampm:
            hh = int(m_ampm.group(1))
            mer = m_ampm.group(2).lower()
            if mer == "pm" and hh < 12:
                hh += 12
            elif mer == "am" and hh == 12:
                hh = 0
            if 0 <= hh <= 23:
                target = target.replace(hour=hh, minute=0, second=0, microsecond=0)
                cleaned = (cleaned[: m_ampm.start()] + " " + cleaned[m_ampm.end() :]).strip()
                explicit_time = True

    cleaned = re.sub(r"\s{2,}", " ", cleaned).strip(" ,.-:")
    if not cleaned:
        cleaned = text

    if target.date() == base.date():
        human_day = "Today"
    elif target.date() == (base + datetime.timedelta(days=1)).date():
        human_day = "Tomorrow"
    else:
        human_day = target.strftime("%Y-%m-%d")

    return {
        "date": target.strftime("%Y-%m-%d"),
        "time": target.strftime("%H:%M") if explicit_time else "",
        "text": cleaned,
        "humanDate": human_day,
    }


class StorageBackend:
    """Separates user data (notes, reminders, shelf, pins) from runtime state cleanly under XDG dirs."""

    def __init__(self, paths: XdgPaths) -> None:
        self.paths = paths
        self.paths.ensure_writable_dirs()
        self._data: dict[str, Any] = self._load_json(
            self.paths.data_file,
            {
                "notes": [
                    {
                        "id": "welcome",
                        "title": "Welcome to ReyPanel",
                        "body": "ReyPanel is ready.\n\n• Toggle anytime with: reypanel toggle\n• Control display brightness, one-click HDR/SDR, audio, Wi-Fi, Bluetooth, and daily tools.",
                        "updated": int(time.time()),
                    }
                ],
                "reminders": [],
                "tasks": [],
                "shelf": [],
                "pinnedClipboard": [],
                "savedCities": [],
            },
        )
        self._state: dict[str, Any] = self._load_json(
            self.paths.state_file,
            {
                "recentApps": [],
                "lastPlayed": None,
                "city": "",
                "lat": 0.0,
                "lon": 0.0,
                "weatherMode": "manual",
            },
        )

    def _load_json(self, path: Path, defaults: dict[str, Any]) -> dict[str, Any]:
        if path.exists():
            try:
                loaded = json.loads(path.read_text(encoding="utf-8"))
                for k, v in defaults.items():
                    loaded.setdefault(k, v)
                return loaded
            except Exception:
                pass
        self._save_json(path, defaults)
        return dict(defaults)

    def _save_json(self, path: Path, payload: dict[str, Any]) -> None:
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            tmp = path.with_suffix(".tmp")
            tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
            tmp.replace(path)
        except OSError:
            pass

    def get_user_state(self) -> dict[str, Any]:
        last_played = self._state.get("lastPlayed")
        if isinstance(last_played, dict):
            last_played = dict(last_played)
            art_url = str(last_played.get("artUrl") or "")
            if art_url.startswith("file://"):
                local_path = urllib.parse.unquote(urllib.parse.urlparse(art_url).path)
                if not local_path or not os.path.exists(local_path):
                    last_played["artUrl"] = ""
        return {
            "notes": list(self._data["notes"]),
            "reminders": list(self._data["reminders"]),
            "tasks": list(self._data.get("tasks", [])),
            "shelf": list(self._data["shelf"]),
            "lastPlayed": last_played,
        }

    def add_task(self, text: str, due: str = "") -> dict[str, Any]:
        tid = f"t_{int(time.time() * 1000)}"
        tasks = list(self._data.get("tasks", []))
        tasks.insert(0, {"id": tid, "text": text, "due": due, "done": False, "created": int(time.time())})
        self._data["tasks"] = tasks
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "tasks": self._data["tasks"]}

    def toggle_task(self, tid: str) -> dict[str, Any]:
        for t in self._data.get("tasks", []):
            if t["id"] == tid:
                t["done"] = not bool(t.get("done", False))
                break
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "tasks": self._data.get("tasks", [])}

    def delete_task(self, tid: str) -> dict[str, Any]:
        self._data["tasks"] = [t for t in self._data.get("tasks", []) if t["id"] != tid]
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "tasks": self._data["tasks"]}

    def save_last_played(self, title: str, artist: str, art_url: str, identity: str) -> None:
        if not title:
            return
        cur = self._state.get("lastPlayed") or {}
        if cur.get("title") == title and cur.get("artist") == artist:
            return
        self._state["lastPlayed"] = {
            "title": title,
            "artist": artist,
            "artUrl": art_url,
            "identity": identity,
        }
        self._save_json(self.paths.state_file, self._state)

    def get_recent_screenshots(self) -> list[dict[str, Any]]:
        from reypanel.core.xdg import get_user_dirs

        pics = get_user_dirs().get("PICTURES", Path.home() / "Pictures")
        candidates = [pics / "Screenshots", pics]
        found: list[tuple[float, Path]] = []
        seen: set[str] = set()
        for folder in candidates:
            if not folder.is_dir():
                continue
            try:
                for p in folder.iterdir():
                    if not p.is_file() or p.suffix.lower() not in (".png", ".jpg", ".jpeg", ".webp"):
                        continue
                    sp = str(p)
                    if sp in seen:
                        continue
                    seen.add(sp)
                    try:
                        found.append((p.stat().st_mtime, p))
                    except OSError:
                        pass
            except OSError:
                continue
        found.sort(key=lambda x: x[0], reverse=True)
        return [
            {"path": str(p), "url": p.as_uri(), "name": p.name, "mtime": int(mt)}
            for mt, p in found[:4]
        ]

    def save_note(self, note_id: str, title: str, body: str) -> dict[str, Any]:
        for n in self._data["notes"]:
            if n["id"] == note_id:
                n["title"] = title or "Untitled Note"
                n["body"] = body
                n["updated"] = int(time.time())
                break
        else:
            self._data["notes"].insert(
                0, {"id": note_id, "title": title or "Untitled Note", "body": body, "updated": int(time.time())}
            )
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "notes": self._data["notes"]}

    def delete_note(self, note_id: str) -> dict[str, Any]:
        self._data["notes"] = [n for n in self._data["notes"] if n["id"] != note_id]
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "notes": self._data["notes"]}

    def add_reminder(self, date_str: str, time_str: str, text: str) -> dict[str, Any]:
        rid = f"r_{int(time.time() * 1000)}"
        self._data["reminders"].append({"id": rid, "date": date_str, "time": time_str, "text": text, "fired": False})
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "reminders": self._data["reminders"]}

    def mark_reminder_fired(self, rid: str) -> dict[str, Any]:
        for r in self._data.get("reminders", []):
            if r.get("id") == rid:
                r["fired"] = True
                break
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "reminders": self._data["reminders"]}

    def delete_reminder(self, rid: str) -> dict[str, Any]:
        self._data["reminders"] = [r for r in self._data["reminders"] if r["id"] != rid]
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "reminders": self._data["reminders"]}

    def add_shelf_file(self, url_or_path: str) -> dict[str, Any]:
        path = urllib.parse.unquote(url_or_path.replace("file://", ""))
        if os.path.exists(path):
            shelf = [s for s in self._data["shelf"] if s["path"] != path]
            p = Path(path)
            shelf.insert(0, {"path": path, "name": p.name, "isDir": p.is_dir(), "ext": p.suffix.lower().lstrip(".")})
            self._data["shelf"] = shelf[:15]
            self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "shelf": self._data["shelf"]}

    def remove_shelf_file(self, path: str) -> dict[str, Any]:
        self._data["shelf"] = [s for s in self._data["shelf"] if s["path"] != path]
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "shelf": self._data["shelf"]}

    def clear_shelf(self) -> dict[str, Any]:
        self._data["shelf"] = []
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True, "shelf": []}

    def get_pinned_clipboard(self) -> list[str]:
        return list(self._data.get("pinnedClipboard", []))

    def toggle_pin_clipboard(self, text: str) -> dict[str, Any]:
        pins = list(self._data.get("pinnedClipboard", []))
        if text in pins:
            pins.remove(text)
        else:
            pins.insert(0, text)
        self._data["pinnedClipboard"] = pins[:20]
        self._save_json(self.paths.data_file, self._data)
        return {"ok": True}

    def get_recent_apps(self) -> list[dict[str, Any]]:
        return list(self._state.get("recentApps", []))

    def record_recent_app(self, item: dict[str, Any]) -> None:
        rec = [r for r in self._state.get("recentApps", []) if r.get("target") != item.get("target")]
        rec.insert(0, item)
        self._state["recentApps"] = rec[:8]
        self._save_json(self.paths.state_file, self._state)

    def get_weather_prefs(self) -> dict[str, Any]:
        return {
            "city": self._state.get("city", ""),
            "lat": self._state.get("lat", 0.0),
            "lon": self._state.get("lon", 0.0),
            "weatherMode": self._state.get("weatherMode", "manual"),
            "savedCities": list(self._data.get("savedCities", [])),
        }

    def save_weather_prefs(self, city: str, lat: float, lon: float, mode: str) -> None:
        self._state["city"] = city
        self._state["lat"] = float(lat)
        self._state["lon"] = float(lon)
        self._state["weatherMode"] = mode
        if mode == "manual" and city:
            saved = [c for c in self._data.get("savedCities", []) if c.get("name", "").lower() != city.lower()]
            saved.insert(0, {"name": city, "lat": float(lat), "lon": float(lon)})
            self._data["savedCities"] = saved[:8]
            self._save_json(self.paths.data_file, self._data)
        self._save_json(self.paths.state_file, self._state)

    def remove_saved_city(self, name: str) -> list[dict[str, Any]]:
        self._data["savedCities"] = [
            c for c in self._data.get("savedCities", []) if c.get("name", "").lower() != name.lower()
        ]
        self._save_json(self.paths.data_file, self._data)
        return list(self._data["savedCities"])

    def get_drives(self) -> dict[str, Any]:
        import psutil

        drives: list[dict[str, Any]] = []
        seen_devs: set[str] = set()
        for p in psutil.disk_partitions(all=False):
            if p.fstype in ("squashfs", "tmpfs", "devtmpfs", "overlay", "autofs", "efivarfs"):
                continue
            if p.mountpoint.startswith(("/snap", "/boot", "/var/lib/docker")):
                continue
            if p.device in seen_devs:
                continue
            seen_devs.add(p.device)
            try:
                u = psutil.disk_usage(p.mountpoint)
                label = "/" if p.mountpoint == "/" else (Path(p.mountpoint).name or p.mountpoint)
                drives.append(
                    {
                        "label": label,
                        "mount": p.mountpoint,
                        "freeGb": round(u.free / (1024 ** 3)),
                        "totalGb": round(u.total / (1024 ** 3)),
                        "percent": round(u.percent),
                    }
                )
            except OSError:
                pass
        return {"drives": drives[:4]}
