# SPDX-License-Identifier: MIT
"""Live Coding Agent & long-running build monitor + external Live Activity JSON-RPC & D-Bus API."""

from __future__ import annotations

import os
import time
from typing import Any

import psutil

# Process name -> (kind, friendly_label, icon, accent)
_BUILD_PROCS: dict[str, tuple[str, str, str, str]] = {
    "cargo": ("build", "Cargo Build", "tools", "#ff9f0a"),
    "rustc": ("build", "Rust Compile", "tools", "#ff9f0a"),
    "cmake": ("build", "CMake Build", "tools", "#19e3eb"),
    "ninja": ("build", "Ninja Build", "tools", "#19e3eb"),
    "make": ("build", "Make Build", "tools", "#19e3eb"),
    "docker": ("build", "Docker Build", "tools", "#0a84ff"),
    "podman": ("build", "Podman Build", "tools", "#bf5af2"),
    "gradle": ("build", "Gradle Build", "tools", "#30d158"),
    "mvn": ("build", "Maven Build", "tools", "#ff9f0a"),
    "nix": ("build", "Nix Build", "tools", "#64e8f8"),
    "vite": ("build", "Vite Build", "tools", "#bf5af2"),
    "webpack": ("build", "Webpack", "tools", "#0a84ff"),
}

_AGENT_PROCS: dict[str, tuple[str, str, str, str]] = {
    "claude": ("agent", "Claude Code", "sparkle", "#ff9f0a"),
    "codex": ("agent", "Codex CLI", "sparkle", "#30d158"),
    "aider": ("agent", "Aider Agent", "sparkle", "#19e3eb"),
    "opencode": ("agent", "OpenCode", "sparkle", "#64e8f8"),
    "cursor-agent": ("agent", "Cursor Agent", "sparkle", "#0a84ff"),
}

_BUILD_MIN_ELAPSED_SEC = 5


def scan_builds_and_agents(min_build_sec: int = _BUILD_MIN_ELAPSED_SEC) -> list[dict[str, Any]]:
    """Scan local user processes for long-running builds and active CLI coding agents."""
    now = time.time()
    my_uid = os.getuid()
    found: list[dict[str, Any]] = []
    seen_keys: set[str] = set()

    for proc in psutil.process_iter(["pid", "name", "cmdline", "create_time", "uids"]):
        try:
            info = proc.info
            uids = info.get("uids")
            if uids and uids.real != my_uid:
                continue
            name = (info.get("name") or "").strip().lower()
            cmdline = info.get("cmdline") or []
            cmd_str = " ".join(cmdline[:4]).lower()
            elapsed = max(0, int(now - float(info.get("create_time") or now)))

            matched: tuple[str, str, str, str] | None = None
            if name in _AGENT_PROCS:
                matched = _AGENT_PROCS[name]
            elif name in _BUILD_PROCS:
                # Filter docker/nix/npm to actual build/compile/test invocations
                if name in ("docker", "podman", "nix") and not any(w in cmd_str for w in ("build", "compose", "develop", "flake")):
                    continue
                if elapsed >= min_build_sec:
                    matched = _BUILD_PROCS[name]
            elif name in ("node", "python3", "python") and cmdline:
                for ak, spec in _AGENT_PROCS.items():
                    if any(ak in str(arg).lower() for arg in cmdline[:3]):
                        matched = spec
                        break

            if matched is None:
                continue
            kind, label, icon, accent = matched
            key = f"{kind}:{label}"
            if key in seen_keys:
                continue
            seen_keys.add(key)

            # Extract compact target/project hint from cmdline
            detail = ""
            if len(cmdline) >= 2:
                arg1 = str(cmdline[1]).strip()
                if arg1 and not arg1.startswith("-") and len(arg1) <= 24:
                    detail = arg1

            found.append(
                {
                    "id": f"auto_{kind}_{name}_{info['pid']}",
                    "kind": kind,
                    "title": label,
                    "subtitle": detail,
                    "pid": int(info["pid"]),
                    "elapsedSec": elapsed,
                    "progress": -1.0,
                    "icon": icon,
                    "accent": accent,
                    "source": "auto",
                }
            )
        except (psutil.NoSuchProcess, psutil.AccessDenied, OSError):
            continue

    # Prefer active agents + longest running build
    found.sort(key=lambda x: (0 if x["kind"] == "agent" else 1, -x["elapsedSec"]))
    return found[:3]


class LiveActivityBackend:
    """Combines automatic build/coding-agent watching with an external JSON-RPC / D-Bus Live Activity API."""

    def __init__(self) -> None:
        self._custom: dict[str, dict[str, Any]] = {}
        self._prev_auto_builds: dict[int, dict[str, Any]] = {}
        self._last_signature: str = ""
        self._dbus_exported = False

    def set_activity(
        self,
        activity_id: str,
        title: str,
        subtitle: str = "",
        progress: float = -1.0,
        icon: str = "sparkle",
        accent: str = "#19e3eb",
        ttl_sec: int = 300,
    ) -> dict[str, Any]:
        aid = (activity_id or "custom").strip()[:48]
        now = time.time()
        prog = float(progress)
        if prog > 1.0:
            prog = min(1.0, prog / 100.0)
        entry = {
            "id": aid,
            "kind": "custom",
            "title": (title or aid).strip()[:64],
            "subtitle": (subtitle or "").strip()[:80],
            "progress": prog if prog >= 0.0 else -1.0,
            "icon": (icon or "sparkle").strip(),
            "accent": (accent or "#19e3eb").strip(),
            "startedAt": now,
            "expiresAt": now + max(5, min(86400, int(ttl_sec or 300))),
            "source": "external",
        }
        self._custom[aid] = entry
        return {"ok": True, "activity": entry, "activities": self.get_snapshot()}

    def clear_activity(self, activity_id: str = "") -> dict[str, Any]:
        aid = (activity_id or "").strip()
        if not aid or aid == "all":
            self._custom.clear()
        else:
            self._custom.pop(aid, None)
        return {"ok": True, "activities": self.get_snapshot()}

    def _prune_expired(self) -> None:
        now = time.time()
        expired = [k for k, v in self._custom.items() if v.get("expiresAt", 0) <= now]
        for k in expired:
            del self._custom[k]

    def get_snapshot(self, auto_items: list[dict[str, Any]] | None = None) -> list[dict[str, Any]]:
        self._prune_expired()
        now = time.time()
        out: list[dict[str, Any]] = []
        for v in self._custom.values():
            item = dict(v)
            item["elapsedSec"] = max(0, int(now - float(v.get("startedAt") or now)))
            out.append(item)
        if auto_items:
            out.extend(auto_items)
        return out[:4]

    def poll(self) -> tuple[list[dict[str, Any]], list[dict[str, Any]], bool]:
        """Poll automatic builds/agents + custom activities. Returns (activities, finished_builds, changed)."""
        auto = scan_builds_and_agents()
        cur_builds = {a["pid"]: a for a in auto if a["kind"] == "build"}
        finished: list[dict[str, Any]] = []

        for pid, prev in self._prev_auto_builds.items():
            if pid not in cur_builds and prev.get("elapsedSec", 0) >= 8:
                finished.append(
                    {
                        "title": prev["title"],
                        "elapsedSec": prev["elapsedSec"],
                        "subtitle": prev.get("subtitle", ""),
                    }
                )
        self._prev_auto_builds = cur_builds

        items = self.get_snapshot(auto)
        sig = "|".join(f"{i['id']}:{i['title']}:{int(i.get('progress', -1)*100)}" for i in items)
        changed = (sig != self._last_signature) or bool(finished)
        self._last_signature = sig
        return items, finished, changed

    async def export_dbus_service(self, bus: Any, on_change: Any) -> bool:
        """Optionally expose `org.reypanel.LiveActivity` on session D-Bus for external script integration."""
        if bus is None or self._dbus_exported:
            return self._dbus_exported
        try:
            from dbus_fast.service import ServiceInterface, method

            backend = self

            class LiveActivityInterface(ServiceInterface):
                def __init__(self) -> None:
                    super().__init__("org.reypanel.LiveActivity")

                @method()
                def SetActivity(
                    self,
                    activity_id: "s",  # type: ignore[valid-type]
                    title: "s",  # type: ignore[valid-type]
                    subtitle: "s",  # type: ignore[valid-type]
                    progress: "d",  # type: ignore[valid-type]
                    icon: "s",  # type: ignore[valid-type]
                    accent: "s",  # type: ignore[valid-type]
                    ttl_sec: "i",  # type: ignore[valid-type]
                ) -> "b":  # type: ignore[valid-type]
                    backend.set_activity(activity_id, title, subtitle, progress, icon, accent, ttl_sec)
                    on_change()
                    return True

                @method()
                def ClearActivity(self, activity_id: "s") -> "b":  # type: ignore[valid-type]
                    backend.clear_activity(activity_id)
                    on_change()
                    return True

            bus.export("/org/reypanel/LiveActivity", LiveActivityInterface())
            await bus.request_name("org.reypanel.LiveActivity")
            self._dbus_exported = True
            return True
        except Exception:
            return False
