# SPDX-License-Identifier: MIT
"""100% local offline file converter (images & media via ffmpeg / ImageMagick, argv-only exec)."""

from __future__ import annotations

import shutil
import urllib.parse
from pathlib import Path
from typing import Any
import os
import uuid

from reypanel.core.cmd import run_cmd_async

IMAGE_FORMATS = {"png", "jpg", "jpeg", "webp", "bmp", "ico"}
MEDIA_FORMATS = {"mp3", "wav", "ogg", "gif", "mp4", "webm"}


class FileConverterBackend:
    """Converts local files without cloud uploads using argv-only subprocess execution."""

    async def pick_file(self, dbus_pool: Any = None) -> dict[str, Any]:
        """Select a local file via XDG Desktop Portal FileChooser (or zenity/kdialog fallback)."""
        if dbus_pool is not None:
            try:
                bus = await dbus_pool.session()
                if bus is not None:
                    import asyncio
                    from dbus_fast import Variant

                    token = f"reypanel_pick_{uuid.uuid4().hex[:10]}"
                    sender = bus.unique_name.lstrip(":").replace(".", "_")
                    req_path = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
                    fut: asyncio.Future[list[str]] = asyncio.get_running_loop().create_future()

                    def _on_msg(msg: Any) -> bool:
                        if getattr(msg, "path", "") == req_path and getattr(msg, "member", "") == "Response":
                            body = getattr(msg, "body", [])
                            if len(body) >= 2 and body[0] == 0 and isinstance(body[1], dict):
                                uris_v = body[1].get("uris")
                                uris = uris_v.value if hasattr(uris_v, "value") else uris_v
                                if not fut.done():
                                    fut.set_result(list(uris or []))
                            elif not fut.done():
                                fut.set_result([])
                        return False

                    bus.add_message_handler(_on_msg)
                    try:
                        intro = await bus.introspect("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop")
                        obj = bus.get_proxy_object("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", intro)
                        fc = obj.get_interface("org.freedesktop.portal.FileChooser")
                        await fc.call_open_file(
                            "",
                            "Select a file to convert",
                            {"handle_token": Variant("s", token), "multiple": Variant("b", False)},
                        )
                        uris = await asyncio.wait_for(fut, timeout=90.0)
                        if uris:
                            return {"ok": True, "path": uris[0]}
                        return {"ok": False, "cancelled": True}
                    finally:
                        bus.remove_message_handler(_on_msg)
            except Exception:
                pass

        # Fallback CLI file pickers (strictly shell=False, LC_ALL=C)
        if shutil.which("zenity"):
            rc, out, _ = await run_cmd_async(["zenity", "--file-selection", "--title=Select file"], timeout=90.0)
            if rc == 0 and out.strip():
                return {"ok": True, "path": out.strip()}
            return {"ok": False, "cancelled": True}
        if shutil.which("kdialog"):
            rc, out, _ = await run_cmd_async(["kdialog", "--getopenfilename", str(Path.home())], timeout=90.0)
            if rc == 0 and out.strip():
                return {"ok": True, "path": out.strip()}
            return {"ok": False, "cancelled": True}
        return {"ok": False, "error": "no_file_picker"}

    def capabilities(self) -> dict[str, Any]:
        return {
            "ffmpeg": bool(shutil.which("ffmpeg")),
            "magick": bool(shutil.which("magick") or shutil.which("convert")),
            "supportedTargets": ["png", "jpg", "webp", "mp3", "gif"],
        }

    async def convert(self, path_or_url: str, target_format: str) -> dict[str, Any]:
        raw_path = urllib.parse.unquote(path_or_url.replace("file://", "")).strip()
        fmt = target_format.strip().lower().lstrip(".")
        if not raw_path or fmt not in (IMAGE_FORMATS | MEDIA_FORMATS):
            return {"ok": False, "error": "unsupported_format"}

        src = Path(raw_path)
        if not src.is_file():
            return {"ok": False, "error": "file_not_found"}

        dst = src.with_suffix(f".{fmt}")
        if dst == src:
            dst = src.with_name(f"{src.stem}_converted.{fmt}")

        # ImageMagick preferred for static images when installed
        if fmt in IMAGE_FORMATS:
            magick = shutil.which("magick") or shutil.which("convert")
            if magick:
                rc, _, err = await run_cmd_async([magick, str(src), str(dst)], timeout=20.0)
                if rc == 0 and dst.exists():
                    return {"ok": True, "outputPath": str(dst), "outputName": dst.name}
                return {"ok": False, "error": err.strip() or "convert_failed"}

        # ffmpeg handles images, audio, and video cleanly offline
        if shutil.which("ffmpeg"):
            cmd = ["ffmpeg", "-y", "-i", str(src)]
            if fmt == "mp3":
                cmd += ["-vn", "-q:a", "2"]
            elif fmt == "gif":
                cmd += ["-vf", "fps=12,scale=640:-1:flags=lanczos"]
            cmd.append(str(dst))
            rc, _, err = await run_cmd_async(cmd, timeout=45.0)
            if rc == 0 and dst.exists():
                return {"ok": True, "outputPath": str(dst), "outputName": dst.name}
            return {"ok": False, "error": err.strip() or "ffmpeg_failed"}

        return {"ok": False, "error": "no_converter_installed"}
