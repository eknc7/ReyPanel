# SPDX-License-Identifier: MIT
"""Local-only Screen Time / application usage tracker stored in $XDG_STATE_HOME/reypanel/."""

from __future__ import annotations

import datetime
import json
import shutil
from pathlib import Path
from typing import Any

from reypanel.core.cmd import run_cmd_async
from reypanel.core.xdg import XdgPaths


class ScreenTimeBackend:
    """Tracks local daily foreground app time with zero external telemetry."""

    def __init__(self, paths: XdgPaths, compositor: str) -> None:
        self.paths = paths
        self.compositor = compositor
        self._file: Path = paths.state_dir / "screentime.json"
        self._data: dict[str, dict[str, int]] = self._load()

    def _load(self) -> dict[str, dict[str, int]]:
        if self._file.exists():
            try:
                raw = json.loads(self._file.read_text(encoding="utf-8"))
                if isinstance(raw, dict):
                    return raw
            except Exception:
                pass
        return {}

    def _save(self) -> None:
        try:
            self._file.parent.mkdir(parents=True, exist_ok=True)
            tmp = self._file.with_suffix(".tmp")
            tmp.write_text(json.dumps(self._data, ensure_ascii=False), encoding="utf-8")
            tmp.replace(self._file)
        except OSError:
            pass

    async def detect_active_app(self) -> str:
        """Query the active compositor for the currently focused application class (best-effort)."""
        if self.compositor == "hyprland" and shutil.which("hyprctl"):
            rc, out, _ = await run_cmd_async(["hyprctl", "-j", "activewindow"], timeout=1.2)
            if rc == 0 and out.strip():
                try:
                    obj = json.loads(out)
                    return str(obj.get("class") or obj.get("initialClass") or "").strip()
                except ValueError:
                    pass
        elif self.compositor == "sway" and shutil.which("swaymsg"):
            rc, out, _ = await run_cmd_async(["swaymsg", "-t", "get_tree"], timeout=1.5)
            if rc == 0 and out.strip():
                try:
                    return self._find_focused_sway(json.loads(out))
                except ValueError:
                    pass
        elif self.compositor == "niri" and shutil.which("niri"):
            rc, out, _ = await run_cmd_async(["niri", "msg", "-j", "focused-window"], timeout=1.2)
            if rc == 0 and out.strip():
                try:
                    obj = json.loads(out)
                    return str(obj.get("app_id") or "").strip()
                except ValueError:
                    pass
        return ""

    def _find_focused_sway(self, node: dict[str, Any]) -> str:
        if node.get("focused") and (node.get("app_id") or node.get("name")):
            return str(node.get("app_id") or node.get("name") or "")
        for child in list(node.get("nodes", [])) + list(node.get("floating_nodes", [])):
            res = self._find_focused_sway(child)
            if res:
                return res
        return ""

    def record_seconds(self, app_name: str, seconds: int = 30) -> None:
        clean = app_name.strip()
        if not clean or clean.lower() == "reypanel":
            return
        today = datetime.date.today().isoformat()
        day_map = self._data.setdefault(today, {})
        day_map[clean] = int(day_map.get(clean, 0)) + max(1, int(seconds))
        # Prune older than 14 days
        cutoff = (datetime.date.today() - datetime.timedelta(days=14)).isoformat()
        self._data = {k: v for k, v in self._data.items() if k >= cutoff}
        self._save()

    def clear(self) -> dict[str, Any]:
        self._data = {}
        self._save()
        return self.get_summary("today")

    def get_summary(self, range_mode: str = "today") -> dict[str, Any]:
        today = datetime.date.today()
        daily_bars: list[dict[str, Any]] = []
        app_totals: dict[str, int] = {}

        for delta in range(6, -1, -1):
            d = today - datetime.timedelta(days=delta)
            key = d.isoformat()
            entries = self._data.get(key, {})
            day_sec = sum(int(v) for v in entries.values())
            daily_bars.append(
                {
                    "date": key,
                    "weekday": d.weekday(),  # 0=Mon..6=Sun
                    "seconds": day_sec,
                    "isToday": delta == 0,
                }
            )
            if range_mode == "7d" or delta == 0:
                for app_name, sec in entries.items():
                    app_totals[app_name] = app_totals.get(app_name, 0) + int(sec)

        total_sec = sum(app_totals.values())
        max_app = max(app_totals.values()) if app_totals else 1
        apps = [
            {
                "name": name,
                "seconds": sec,
                "fraction": round(sec / max(1, max_app), 3),
            }
            for name, sec in sorted(app_totals.items(), key=lambda x: -x[1])[:8]
        ]

        return {
            "range": range_mode,
            "totalSeconds": total_sec,
            "daily": daily_bars,
            "apps": apps,
        }
