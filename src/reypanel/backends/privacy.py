# SPDX-License-Identifier: MIT
"""Process-aware PipeWire microphone & /dev/video* camera privacy monitor and active call detector."""

from __future__ import annotations

import os
import re
import shutil
import time
from pathlib import Path
from typing import Any

from reypanel.core.cmd import run_cmd_async

_IGNORED_AUDIO_APPS = {
    "reypanel",
    "pavucontrol",
    "pulsemixer",
    "easyeffects",
    "pipewire",
    "wireplumber",
    "plasma-pa",
    "plasmashell",
    "kded6",
    "xdg-desktop-portal",
}

_CALL_APP_KEYWORDS = (
    "discord",
    "vesktop",
    "webcord",
    "armcord",
    "zoom",
    "teams",
    "slack",
    "telegram",
    "signal",
    "element",
    "skype",
    "webex",
    "jitsi",
    "meet",
    "mumble",
    "teamspeak",
    "obs",
    "brave",
    "chromium",
    "chrome",
    "firefox",
    "librewolf",
    "vivaldi",
    "zen",
)


def parse_source_outputs(raw: str) -> list[dict[str, Any]]:
    """Parse `pactl list source-outputs` into active non-monitor mic capture streams."""
    apps: list[dict[str, Any]] = []
    seen: set[str] = set()
    for blk in re.split(r"(?=Source Output #\d+)", raw or ""):
        if "Source Output #" not in blk:
            continue
        # Ignore peak-level meters & monitor streams
        if 'media.name = "Peak detect"' in blk or "monitor" in blk.lower() and "application.process.binary" not in blk:
            continue
        if 'node.dont-reconnect = "true"' in blk and "Peak detect" in blk:
            continue

        m_app = re.search(r'application\.name\s*=\s*"([^"]+)"', blk)
        m_bin = re.search(r'application\.process\.binary\s*=\s*"([^"]+)"', blk)
        m_pid = re.search(r'application\.process\.id\s*=\s*"(\d+)"', blk)
        m_media = re.search(r'media\.name\s*=\s*"([^"]+)"', blk)
        m_corked = re.search(r"Corked:\s*(\w+)", blk)

        if m_corked and m_corked.group(1).strip().lower() == "yes":
            continue

        app_name = (m_app.group(1) if m_app else (m_bin.group(1) if m_bin else "")).strip()
        binary = (m_bin.group(1) if m_bin else app_name).strip().lower()
        media_name = (m_media.group(1) if m_media else "").strip()
        if not app_name or binary in _IGNORED_AUDIO_APPS or app_name.lower() in _IGNORED_AUDIO_APPS:
            continue
        if "peak detect" in media_name.lower() or "cava" in binary:
            continue

        key = app_name.lower()
        if key in seen:
            continue
        seen.add(key)
        apps.append(
            {
                "app": app_name,
                "binary": binary,
                "pid": int(m_pid.group(1)) if m_pid else 0,
            }
        )
    return apps


def scan_camera_holders(proc_root: Path | None = None, self_pid: int | None = None) -> list[dict[str, Any]]:
    """Detect user processes currently holding `/dev/video*` open via pure `/proc/<pid>/fd` inspection."""
    root = proc_root or Path("/proc")
    my_pid = self_pid if self_pid is not None else os.getpid()
    holders: list[dict[str, Any]] = []
    seen: set[str] = set()

    try:
        entries = list(root.iterdir())
    except OSError:
        return []

    for pdir in entries:
        if not pdir.name.isdigit():
            continue
        pid = int(pdir.name)
        if pid == my_pid:
            continue
        fd_dir = pdir / "fd"
        try:
            fds = list(fd_dir.iterdir())
        except OSError:
            continue

        video_dev = ""
        for fd in fds:
            try:
                target = os.readlink(fd)
            except OSError:
                continue
            if target.startswith("/dev/video"):
                video_dev = target
                break

        if not video_dev:
            continue

        comm = ""
        try:
            comm = (pdir / "comm").read_text(encoding="utf-8", errors="ignore").strip()
        except OSError:
            pass
        if not comm:
            comm = f"PID {pid}"
        low = comm.lower()
        # Ignore PipeWire/WirePlumber/ffmpeg mirror itself when ReyPanel runs its own mirror
        if low in ("pipewire", "wireplumber", "xdg-desktop-por", "reypanel"):
            continue
        if low in seen:
            continue
        seen.add(low)
        holders.append({"app": comm, "binary": low, "pid": pid, "device": video_dev})

    return holders


def _is_call_candidate(app_name: str, binary: str) -> bool:
    hay = f"{app_name} {binary}".lower()
    return any(k in hay for k in _CALL_APP_KEYWORDS)


class PrivacyAndCallBackend:
    """Tracks live Mic & Camera holders, emits takeover pulses on new activation, and detects active calls."""

    def __init__(self) -> None:
        self._prev_mic_apps: set[str] = set()
        self._prev_cam_apps: set[str] = set()
        self._call_started_at: float = 0.0
        self._call_app: str = ""
        self._last_state: dict[str, Any] = {
            "micActive": False,
            "micApps": [],
            "camActive": False,
            "camApps": [],
            "inCall": False,
            "callApp": "",
            "callDurationSec": 0,
            "pulse": None,
        }
        self._ignored_cam_pids: set[int] = set()

    def set_ignored_camera_pid(self, pid: int | None) -> None:
        self._ignored_cam_pids = {pid} if (pid and pid > 0) else set()

    async def poll(self) -> tuple[dict[str, Any], bool]:
        """Poll mic & camera usage. Returns (state_dict, changed_or_pulse)."""
        mic_holders: list[dict[str, Any]] = []
        if shutil.which("pactl"):
            rc, out, _ = await run_cmd_async(["pactl", "list", "source-outputs"], timeout=1.8)
            if rc == 0:
                mic_holders = parse_source_outputs(out)

        cam_holders = [
            h for h in scan_camera_holders() if h.get("pid") not in self._ignored_cam_pids
        ]

        mic_names = [h["app"] for h in mic_holders]
        cam_names = [h["app"] for h in cam_holders]
        mic_set = {n.lower() for n in mic_names}
        cam_set = {n.lower() for n in cam_names}

        new_cam = [n for n in cam_names if n.lower() not in self._prev_cam_apps]
        new_mic = [n for n in mic_names if n.lower() not in self._prev_mic_apps]

        pulse: dict[str, Any] | None = None
        if new_cam:
            pulse = {"kind": "camera", "app": new_cam[0]}
        elif new_mic:
            pulse = {"kind": "mic", "app": new_mic[0]}

        self._prev_mic_apps = mic_set
        self._prev_cam_apps = cam_set

        # Active call heuristic: a known meeting/voice/browser app using mic, or both mic + cam active
        call_app = ""
        for h in mic_holders:
            if _is_call_candidate(h["app"], h["binary"]):
                call_app = h["app"]
                break
        if not call_app and mic_holders and cam_holders:
            call_app = mic_holders[0]["app"]

        in_call = bool(call_app)
        now = time.monotonic()
        if in_call:
            if self._call_started_at <= 0 or self._call_app != call_app:
                self._call_started_at = now
                self._call_app = call_app
            call_dur = max(0, int(now - self._call_started_at))
        else:
            self._call_started_at = 0.0
            self._call_app = ""
            call_dur = 0

        state = {
            "micActive": len(mic_names) > 0,
            "micApps": mic_names,
            "camActive": len(cam_names) > 0,
            "camApps": cam_names,
            "inCall": in_call,
            "callApp": call_app,
            "callDurationSec": call_dur,
            "pulse": pulse,
        }

        prev = self._last_state
        changed = (
            pulse is not None
            or state["micActive"] != prev["micActive"]
            or state["micApps"] != prev["micApps"]
            or state["camActive"] != prev["camActive"]
            or state["camApps"] != prev["camApps"]
            or state["inCall"] != prev["inCall"]
            or state["callApp"] != prev["callApp"]
        )
        self._last_state = state
        return state, changed

    @property
    def current_state(self) -> dict[str, Any]:
        return self._last_state
