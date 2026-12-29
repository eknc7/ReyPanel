# SPDX-License-Identifier: MIT
"""Wayland clipboard history backend (ext-data-control-v1 / Klipper D-Bus) with password-manager secret exclusion."""

from __future__ import annotations

import asyncio
import hashlib
import os
import re
import shutil
import time
from pathlib import Path
from typing import Any

from reypanel.core.cmd import c_locale_env, run_cmd_async
from reypanel.core.config import ConfigManager

from .dbus_conn import DBusPool
from .storage import StorageBackend

# Standard secret MIME hints set by KeePassXC, Bitwarden, 1Password, Pass, KDE Wallet, etc.
SECRET_MIME_TYPES = {
    "x-kde-passwordmanagerhint",
    "application/x-keepassxc-secret",
    "application/vnd.1password.secret",
    "application/x-bitwarden-secret",
    "x-password-manager-secret",
}


def is_secret_clipboard(mime_types: list[str]) -> bool:
    """Return True if any offered MIME type signals sensitive password-manager content."""
    for m in mime_types:
        low = m.strip().lower()
        if low in SECRET_MIME_TYPES or "passwordmanagerhint" in low or low.endswith("-secret"):
            return True
    return False


def classify_clipboard_text(text: str) -> str:
    stripped = text.strip()
    if re.match(r"^https?://", stripped):
        return "link"
    if stripped.startswith("/") and os.path.exists(stripped):
        return "file"
    return "text"


class ClipboardBackend:
    """Records clipboard history while excluding secrets and respecting GNOME Mutter restrictions."""

    def __init__(
        self,
        dbus: DBusPool,
        config: ConfigManager,
        storage: StorageBackend,
        compositor: str,
    ) -> None:
        self.dbus = dbus
        self.config = config
        self.storage = storage
        self.compositor = compositor
        # Entries: {"text": str, "kind": str, "imagePath": str, "timestamp": int}
        self._history: list[dict[str, Any]] = []
        self._thumb_dir: Path = storage.paths.cache_dir / "clip_thumbs"
        self._watch_task: asyncio.Task[None] | None = None
        self._watch_proc: asyncio.subprocess.Process | None = None
        self.paused: bool = bool(config.get("clipboard", "paused", False))
        self.backend_name: str = self._detect_backend()

    def _detect_backend(self) -> str:
        if self.compositor == "gnome":
            return "gnome-restricted"
        if shutil.which("wl-paste"):
            return "ext-data-control-v1"
        if self.compositor == "kde":
            return "klipper-dbus"
        return "none"

    @property
    def available(self) -> bool:
        return self.backend_name not in ("none", "gnome-restricted")

    def start_watcher(self) -> None:
        if self.backend_name != "ext-data-control-v1" or not shutil.which("wl-paste"):
            return
        if self._watch_task and not self._watch_task.done():
            return

        async def _watch() -> None:
            try:
                # Watch clipboard change notifications using wl-paste --watch
                self._watch_proc = await asyncio.create_subprocess_exec(
                    "wl-paste",
                    "--watch",
                    "echo",
                    "CHANGED",
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL,
                    env=c_locale_env(),
                )
                assert self._watch_proc.stdout is not None
                while True:
                    line = await self._watch_proc.stdout.readline()
                    if not line:
                        break
                    await self.capture_current_selection()
            except asyncio.CancelledError:
                pass
            except Exception:
                pass

        self._watch_task = asyncio.create_task(_watch())

    def stop(self) -> None:
        if self._watch_task and not self._watch_task.done():
            self._watch_task.cancel()
        if self._watch_proc and self._watch_proc.returncode is None:
            try:
                self._watch_proc.terminate()
            except OSError:
                pass

    async def capture_current_selection(self) -> bool:
        """Read current Wayland selection after checking offered MIME types for secret hints."""
        if self.paused or not shutil.which("wl-paste"):
            return False
        rc_m, mimes_raw, _ = await run_cmd_async(["wl-paste", "--list-types"], timeout=1.5)
        if rc_m != 0:
            return False
        mimes = [m.strip() for m in mimes_raw.splitlines() if m.strip()]
        if bool(self.config.get("clipboard", "ignore_secrets", True)) and is_secret_clipboard(mimes):
            return False

        # Capture image selections (e.g. copied screenshots) cleanly into $XDG_CACHE_HOME/reypanel/clip_thumbs
        img_mime = next((m for m in mimes if m in ("image/png", "image/jpeg", "image/webp")), None)
        if img_mime and not any(m.startswith("text/") for m in mimes):
            return await self._capture_image_selection(img_mime)

        if not any(m.startswith("text/") or m == "UTF8_STRING" for m in mimes):
            return False

        rc_t, text, _ = await run_cmd_async(["wl-paste", "--no-newline"], timeout=1.5)
        if rc_t != 0 or not text:
            return False
        self.record_entry(text, mimes)
        return True

    async def _capture_image_selection(self, mime: str) -> bool:
        try:
            proc = await asyncio.create_subprocess_exec(
                "wl-paste",
                "--type",
                mime,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.DEVNULL,
                env=c_locale_env(),
            )
            data, _ = await asyncio.wait_for(proc.communicate(), timeout=2.5)
            if proc.returncode != 0 or not data or len(data) > 15 * 1024 * 1024:
                return False
            self._thumb_dir.mkdir(parents=True, exist_ok=True)
            ext = "png" if "png" in mime else ("webp" if "webp" in mime else "jpg")
            digest = hashlib.sha256(data).hexdigest()[:16]
            img_path = self._thumb_dir / f"clip_{digest}.{ext}"
            if not img_path.exists():
                img_path.write_bytes(data)
            max_items = int(self.config.get("clipboard", "max_items", 30))
            uri = img_path.as_uri()
            self._history = [h for h in self._history if h.get("imagePath") != uri]
            self._history.insert(
                0,
                {
                    "text": str(img_path),
                    "kind": "image",
                    "imagePath": uri,
                    "timestamp": int(time.time()),
                },
            )
            self._history = self._history[:max_items]
            return True
        except Exception:
            return False

    def record_entry(self, text: str, mime_types: list[str] | None = None) -> bool:
        """Record a clipboard string into history unless paused or flagged as secret."""
        if self.paused or not text:
            return False
        if mime_types and bool(self.config.get("clipboard", "ignore_secrets", True)) and is_secret_clipboard(mime_types):
            return False
        max_items = int(self.config.get("clipboard", "max_items", 30))
        self._history = [h for h in self._history if h.get("text") != text]
        self._history.insert(
            0,
            {
                "text": text,
                "kind": classify_clipboard_text(text),
                "imagePath": "",
                "timestamp": int(time.time()),
            },
        )
        self._history = self._history[:max_items]
        return True

    def delete_entry(self, text: str) -> dict[str, Any]:
        self._history = [h for h in self._history if h.get("text") != text and h.get("imagePath") != text]
        return {"ok": True}

    async def get_items(self) -> dict[str, Any]:
        if self.backend_name == "gnome-restricted":
            return {"available": False, "paused": self.paused, "backend": self.backend_name, "items": []}

        raw_entries = list(self._history)
        if not raw_entries and self.compositor == "kde":
            raw_entries = [
                {"text": t, "kind": classify_clipboard_text(t), "imagePath": "", "timestamp": int(time.time())}
                for t in await self._read_klipper_dbus()
            ]

        pinned = set(self.storage.get_pinned_clipboard())
        items: list[dict[str, Any]] = []
        for idx, entry in enumerate(raw_entries):
            txt = str(entry.get("text") or "")
            if not txt:
                continue
            items.append(
                {
                    "index": idx,
                    "text": txt,
                    "preview": txt[:180],
                    "kind": str(entry.get("kind") or classify_clipboard_text(txt)),
                    "imagePath": str(entry.get("imagePath") or ""),
                    "timestamp": int(entry.get("timestamp") or time.time()),
                    "pinned": txt in pinned,
                }
            )
        items.sort(key=lambda x: (0 if x["pinned"] else 1, x["index"]))
        return {
            "available": self.available or (self.compositor == "kde"),
            "paused": self.paused,
            "backend": self.backend_name,
            "items": items,
        }

    async def _read_klipper_dbus(self) -> list[str]:
        bus = await self.dbus.session()
        if bus is None:
            return []
        out: list[str] = []
        try:
            intro = await bus.introspect("org.kde.klipper", "/klipper")
            obj = bus.get_proxy_object("org.kde.klipper", "/klipper", intro)
            iface = obj.get_interface("org.kde.klipper.klipper")
            for i in range(20):
                try:
                    txt = str(await iface.call_get_clipboard_history_item(i)).rstrip("\n")
                    if txt:
                        out.append(txt)
                except Exception:
                    break
        except Exception:
            pass
        return out

    async def copy_text(self, text: str) -> dict[str, Any]:
        if shutil.which("wl-copy"):
            try:
                proc = await asyncio.create_subprocess_exec(
                    "wl-copy",
                    stdin=asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.DEVNULL,
                    stderr=asyncio.subprocess.DEVNULL,
                    env=c_locale_env(),
                )
                await asyncio.wait_for(proc.communicate(text.encode("utf-8")), timeout=2.0)
                return {"ok": proc.returncode == 0}
            except Exception:
                pass
        bus = await self.dbus.session()
        if bus is not None and self.compositor == "kde":
            try:
                intro = await bus.introspect("org.kde.klipper", "/klipper")
                obj = bus.get_proxy_object("org.kde.klipper", "/klipper", intro)
                iface = obj.get_interface("org.kde.klipper.klipper")
                await iface.call_set_clipboard_contents(text)
                return {"ok": True}
            except Exception:
                pass
        return {"ok": False}

    async def clear(self) -> dict[str, Any]:
        self._history = []
        bus = await self.dbus.session()
        if bus is not None and self.compositor == "kde":
            try:
                intro = await bus.introspect("org.kde.klipper", "/klipper")
                obj = bus.get_proxy_object("org.kde.klipper", "/klipper", intro)
                iface = obj.get_interface("org.kde.klipper.klipper")
                await iface.call_clear_clipboard_history()
            except Exception:
                pass
        return {"ok": True}

    def toggle_paused(self) -> dict[str, Any]:
        self.paused = not self.paused
        return {"ok": True, "paused": self.paused}
