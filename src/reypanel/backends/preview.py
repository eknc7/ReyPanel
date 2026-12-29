# SPDX-License-Identifier: MIT
"""Safe, local-only Quick File Preview reader (images, UTF-8 text/code, and folder metadata)."""

from __future__ import annotations

import datetime
import mimetypes
import urllib.parse
from pathlib import Path
from typing import Any

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".svg"}
TEXT_EXTS = {
    ".txt", ".md", ".markdown", ".json", ".toml", ".yaml", ".yml", ".ini", ".conf", ".cfg",
    ".py", ".cpp", ".cc", ".c", ".h", ".hpp", ".qml", ".js", ".ts", ".rs", ".go", ".sh",
    ".css", ".html", ".xml", ".csv", ".log", ".nix", ".desktop", ".spec",
}
MAX_TEXT_BYTES = 12 * 1024


def format_file_size(num_bytes: int) -> str:
    n = float(max(0, num_bytes))
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024.0 or unit == "TB":
            return f"{int(n)} B" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024.0
    return f"{int(num_bytes)} B"


class QuickPreviewBackend:
    """Inspects local paths safely without executing external commands."""

    def inspect(self, path_or_url: str) -> dict[str, Any]:
        raw = urllib.parse.unquote(path_or_url.replace("file://", "")).strip()
        if not raw:
            return {"ok": False, "error": "empty_path"}

        p = Path(raw).expanduser()
        if not p.exists():
            return {"ok": False, "error": "not_found", "path": str(p)}

        try:
            st = p.stat()
            mtime_str = datetime.datetime.fromtimestamp(st.st_mtime).strftime("%Y-%m-%d %H:%M")
        except OSError:
            return {"ok": False, "error": "stat_failed", "path": str(p)}

        parent_dir = str(p.parent)
        if p.is_dir():
            entries: list[dict[str, Any]] = []
            try:
                for child in sorted(p.iterdir(), key=lambda c: (not c.is_dir(), c.name.lower()))[:14]:
                    entries.append({"name": child.name, "isDir": child.is_dir(), "path": str(child)})
            except OSError:
                pass
            return {
                "ok": True,
                "path": str(p),
                "url": p.as_uri(),
                "name": p.name or str(p),
                "parentDir": parent_dir,
                "isDir": True,
                "kind": "dir",
                "sizeBytes": 0,
                "sizeLabel": f"{len(entries)} items",
                "mtimeLabel": mtime_str,
                "mime": "inode/directory",
                "textPreview": "",
                "dirItems": entries,
            }

        ext = p.suffix.lower()
        mime, _ = mimetypes.guess_type(str(p))
        mime_str = mime or "application/octet-stream"

        if ext in IMAGE_EXTS or mime_str.startswith("image/"):
            return {
                "ok": True,
                "path": str(p),
                "url": p.as_uri(),
                "name": p.name,
                "parentDir": parent_dir,
                "isDir": False,
                "kind": "image",
                "sizeBytes": st.st_size,
                "sizeLabel": format_file_size(st.st_size),
                "mtimeLabel": mtime_str,
                "mime": mime_str,
                "textPreview": "",
                "dirItems": [],
            }

        is_text_candidate = ext in TEXT_EXTS or mime_str.startswith("text/") or st.st_size <= 4096
        if is_text_candidate:
            try:
                raw_bytes = p.read_bytes()[:MAX_TEXT_BYTES]
                if b"\x00" not in raw_bytes:
                    decoded = raw_bytes.decode("utf-8", errors="replace")
                    lines = decoded.splitlines()[:90]
                    return {
                        "ok": True,
                        "path": str(p),
                        "url": p.as_uri(),
                        "name": p.name,
                        "parentDir": parent_dir,
                        "isDir": False,
                        "kind": "text",
                        "sizeBytes": st.st_size,
                        "sizeLabel": format_file_size(st.st_size),
                        "mtimeLabel": mtime_str,
                        "mime": mime_str,
                        "textPreview": "\n".join(lines),
                        "dirItems": [],
                    }
            except OSError:
                pass

        return {
            "ok": True,
            "path": str(p),
            "url": p.as_uri(),
            "name": p.name,
            "parentDir": parent_dir,
            "isDir": False,
            "kind": "binary",
            "sizeBytes": st.st_size,
            "sizeLabel": format_file_size(st.st_size),
            "mtimeLabel": mtime_str,
            "mime": mime_str,
            "textPreview": "",
            "dirItems": [],
        }
