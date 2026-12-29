# SPDX-License-Identifier: MIT
"""Quick Search backend: Freedesktop .desktop apps + XDG user-dirs recent files with safe shell=False launch."""

from __future__ import annotations

import locale
import os
from pathlib import Path
from typing import Any

from reypanel.core.cmd import launch_desktop_exec, open_path_or_url, parse_desktop_exec
from reypanel.core.xdg import get_user_dirs

from .storage import StorageBackend


class SearchBackend:
    def __init__(self, storage: StorageBackend) -> None:
        self.storage = storage

    def _active_lang(self) -> str:
        loc = locale.getlocale()[0] or os.environ.get("LANG", "en")
        return loc.split("_")[0].split(".")[0].lower()

    def list_apps(self) -> list[dict[str, Any]]:
        """Enumerate installed Freedesktop .desktop applications cleanly without executing anything."""
        lang = self._active_lang()
        lang_key = f"Name[{lang}]="
        app_dirs = [
            Path.home() / ".local/share/applications",
            Path("/usr/share/applications"),
            Path("/var/lib/flatpak/exports/share/applications"),
        ]
        apps: list[dict[str, Any]] = []
        seen_names: set[str] = set()
        for d in app_dirs:
            if not d.is_dir():
                continue
            for f in d.glob("*.desktop"):
                try:
                    txt = f.read_text(encoding="utf-8", errors="ignore")
                except OSError:
                    continue
                if "NoDisplay=true" in txt or "Hidden=true" in txt:
                    continue
                name = ""
                loc_name = ""
                exec_cmd = ""
                icon = ""
                in_entry = False
                for line in txt.splitlines():
                    if line.startswith("["):
                        in_entry = line.strip() == "[Desktop Entry]"
                        continue
                    if not in_entry:
                        continue
                    if line.startswith("Name=") and not name:
                        name = line.split("=", 1)[1].strip()
                    elif line.startswith(lang_key):
                        loc_name = line.split("=", 1)[1].strip()
                    elif line.startswith("Exec=") and not exec_cmd:
                        exec_cmd = line.split("=", 1)[1].strip()
                    elif line.startswith("Icon=") and not icon:
                        icon = line.split("=", 1)[1].strip()
                disp_name = loc_name or name
                if not disp_name or not exec_cmd or not parse_desktop_exec(exec_cmd):
                    continue
                if disp_name.lower() in seen_names:
                    continue
                seen_names.add(disp_name.lower())
                apps.append({"name": disp_name, "target": str(f), "exec": exec_cmd, "icon": icon or "app"})
        return apps

    def search(self, query: str = "") -> dict[str, Any]:
        q = query.strip().lower()
        user_dirs = get_user_dirs()
        scan_dirs = [user_dirs["DESKTOP"], user_dirs["DOWNLOAD"], user_dirs["DOCUMENTS"]]

        if not q:
            items: list[dict[str, Any]] = list(self.storage.get_recent_apps()[:6])
            files: list[tuple[float, Path]] = []
            for d in scan_dirs:
                if d.is_dir():
                    try:
                        for entry in d.iterdir():
                            if entry.name.startswith("."):
                                continue
                            try:
                                files.append((entry.stat().st_mtime, entry))
                            except OSError:
                                pass
                    except OSError:
                        pass
            files.sort(key=lambda x: x[0], reverse=True)
            for _, p in files[:10]:
                items.append(
                    {
                        "type": "file",
                        "name": p.name,
                        "subtitle": p.parent.name,
                        "target": str(p),
                        "icon": "folder" if p.is_dir() else "document",
                    }
                )
            return {"items": items[:10], "mode": "recent"}

        results: list[dict[str, Any]] = []
        expanded = os.path.expanduser(query.strip())
        if os.path.exists(expanded):
            results.append(
                {
                    "score": 0,
                    "type": "file",
                    "name": os.path.basename(expanded) or expanded,
                    "subtitle": expanded,
                    "target": expanded,
                    "icon": "folder" if os.path.isdir(expanded) else "document",
                }
            )

        lang = self._active_lang()
        lang_key = f"Name[{lang}]="
        app_dirs = [
            Path.home() / ".local/share/applications",
            Path("/usr/share/applications"),
            Path("/var/lib/flatpak/exports/share/applications"),
        ]
        seen_names: set[str] = set()
        for d in app_dirs:
            if not d.is_dir():
                continue
            for f in d.glob("*.desktop"):
                try:
                    txt = f.read_text(encoding="utf-8", errors="ignore")
                except OSError:
                    continue
                if "NoDisplay=true" in txt or "Hidden=true" in txt:
                    continue
                name = ""
                loc_name = ""
                exec_cmd = ""
                icon = ""
                comment = ""
                in_entry = False
                for line in txt.splitlines():
                    if line.startswith("["):
                        in_entry = line.strip() == "[Desktop Entry]"
                        continue
                    if not in_entry:
                        continue
                    if line.startswith("Name=") and not name:
                        name = line.split("=", 1)[1].strip()
                    elif line.startswith(lang_key):
                        loc_name = line.split("=", 1)[1].strip()
                    elif line.startswith("Exec=") and not exec_cmd:
                        exec_cmd = line.split("=", 1)[1].strip()
                    elif line.startswith("Icon=") and not icon:
                        icon = line.split("=", 1)[1].strip()
                    elif line.startswith("Comment=") and not comment:
                        comment = line.split("=", 1)[1].strip()
                disp_name = loc_name or name
                if not disp_name or not exec_cmd or not parse_desktop_exec(exec_cmd):
                    continue
                hay = f"{disp_name} {name} {comment} {f.stem}".lower()
                if q in hay and disp_name.lower() not in seen_names:
                    seen_names.add(disp_name.lower())
                    score = 0 if disp_name.lower().startswith(q) else 1
                    results.append(
                        {
                            "score": score,
                            "type": "app",
                            "name": disp_name,
                            "subtitle": comment,
                            "target": exec_cmd,
                            "desktop": str(f),
                            "icon": icon or "application-x-executable",
                        }
                    )

        for d in [user_dirs["DESKTOP"], user_dirs["DOCUMENTS"], user_dirs["DOWNLOAD"], user_dirs["PICTURES"]]:
            if d.is_dir():
                try:
                    for entry in d.iterdir():
                        if q in entry.name.lower():
                            results.append(
                                {
                                    "score": 2,
                                    "type": "file",
                                    "name": entry.name,
                                    "subtitle": str(entry.parent),
                                    "target": str(entry),
                                    "icon": "folder" if entry.is_dir() else "document",
                                }
                            )
                except OSError:
                    pass

        results.sort(key=lambda x: (x.get("score", 3), len(x["name"])))
        return {"items": results[:12], "mode": "search"}

    def launch(self, item_type: str, target: str, name: str = "", icon: str = "") -> dict[str, Any]:
        if item_type in ("file", "url"):
            ok = open_path_or_url(target)
        else:
            ok = launch_desktop_exec(target)
        if ok and name:
            self.storage.record_recent_app(
                {"type": item_type, "name": name, "subtitle": "", "target": target, "icon": icon or "application-x-executable"}
            )
        return {"ok": ok}
