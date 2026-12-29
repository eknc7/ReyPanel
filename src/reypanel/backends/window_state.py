# SPDX-License-Identifier: MIT
"""Compositor-aware maximized, top-overlapping & fullscreen window detector for Auto-Hide & Thin-Line Island modes."""

from __future__ import annotations

import json
import shutil
from pathlib import Path
from typing import Any, Callable

from reypanel.core.cmd import run_cmd_async

_KWIN_PLUGIN_NAME = "reypanel_window_watch"
_KWIN_BUS_NAME = "org.reypanel.WindowWatcher"
_KWIN_OBJ_PATH = "/State"

_KWIN_WATCHER_JS = r"""// SPDX-License-Identifier: MIT
// Event-driven active/top-overlapping window watcher for ReyPanel on KDE KWin 6.

function emitReyState() {
    try {
        var wins = workspace.stackingOrder || [];
        var maximized = false;
        var fullscreen = false;
        var appId = "";
        var curDesk = workspace.currentDesktop;

        for (var i = wins.length - 1; i >= 0; --i) {
            var c = wins[i];
            if (!c || !c.normalWindow || c.minimized)
                continue;
            var rc = String(c.resourceClass || c.resourceName || "");
            if (rc.toLowerCase().indexOf("reypanel") !== -1)
                continue;
            if (c.desktops && c.desktops.length > 0 && curDesk) {
                var onDesk = false;
                for (var d = 0; d < c.desktops.length; ++d) {
                    if (c.desktops[d] === curDesk) { onDesk = true; break; }
                }
                if (!onDesk) continue;
            }
            var g = c.frameGeometry;
            var area = workspace.clientArea(KWin.MaximizeArea, c);
            if (!g || !area)
                continue;
            var isFull = !!c.fullScreen;
            var isMax = (g.width >= area.width - 24 && g.height >= area.height - 24);
            var nearTopCenter = (g.y <= area.y + 46)
                && (g.x < area.x + area.width * 0.78)
                && (g.x + g.width > area.x + area.width * 0.22);
            if (isFull) fullscreen = true;
            if (isMax || nearTopCenter) maximized = true;
            if (!appId) appId = rc;
        }

        callDBus(
            "org.reypanel.WindowWatcher",
            "/State",
            "org.reypanel.WindowWatcher",
            "Update",
            maximized,
            fullscreen,
            appId
        );
    } catch (e) {}
}

function hookWindow(w) {
    if (!w || !w.normalWindow) return;
    try {
        w.frameGeometryChanged.connect(emitReyState);
        w.fullScreenChanged.connect(emitReyState);
        w.minimizedChanged.connect(emitReyState);
        w.closed.connect(emitReyState);
    } catch (e) {}
}

workspace.windowActivated.connect(emitReyState);
workspace.windowAdded.connect(function(w) { hookWindow(w); emitReyState(); });
workspace.windowRemoved.connect(emitReyState);
workspace.currentDesktopChanged.connect(emitReyState);

var existing = workspace.windowList ? workspace.windowList() : [];
for (var j = 0; j < existing.length; ++j) hookWindow(existing[j]);
emitReyState();
"""


class WindowStateBackend:
    """Detects whether a normal Wayland window covers the top edge or is fullscreen (event-driven on KDE KWin 6)."""

    def __init__(self, compositor: str) -> None:
        self.compositor = compositor
        self._kwin_bus: Any = None
        self._kwin_script_path: Path | None = None
        self._last_kwin_state: dict[str, Any] = {
            "maximized": False,
            "fullscreen": False,
            "appId": "",
            "supported": compositor == "kde",
        }

    @property
    def supported(self) -> bool:
        if self.compositor == "kde":
            return True
        if self.compositor == "hyprland" and shutil.which("hyprctl"):
            return True
        if self.compositor == "sway" and shutil.which("swaymsg"):
            return True
        if self.compositor == "niri" and shutil.which("niri"):
            return True
        return False

    async def start_kwin_watcher(
        self,
        dbus_pool: Any,
        runtime_dir: Path,
        on_change: Callable[[dict[str, Any]], None],
    ) -> bool:
        """Register D-Bus receiver and load lightweight KWin 6 script for instant (<1ms) window state events."""
        if self.compositor != "kde":
            return False
        bus = await dbus_pool.session()
        if bus is None:
            return False
        try:
            from dbus_fast.service import ServiceInterface, method

            backend = self

            class _WatcherIface(ServiceInterface):
                def __init__(self) -> None:
                    super().__init__(_KWIN_BUS_NAME)

                def _update_impl(self, maximized: bool, fullscreen: bool, app_id: str) -> None:
                    st = {
                        "maximized": bool(maximized),
                        "fullscreen": bool(fullscreen),
                        "appId": str(app_id or ""),
                        "supported": True,
                    }
                    prev = backend._last_kwin_state
                    if (
                        st["maximized"] != prev.get("maximized")
                        or st["fullscreen"] != prev.get("fullscreen")
                        or st["appId"] != prev.get("appId")
                    ):
                        backend._last_kwin_state = st
                        on_change(st)

                _update_impl.__annotations__ = {"maximized": "b", "fullscreen": "b", "app_id": "s"}
                Update = method(name="Update")(_update_impl)

            self._kwin_bus = bus
            bus.export(_KWIN_OBJ_PATH, _WatcherIface())
            await bus.request_name(_KWIN_BUS_NAME)

            runtime_dir.mkdir(parents=True, exist_ok=True)
            script_path = runtime_dir / f"{_KWIN_PLUGIN_NAME}.js"
            script_path.write_text(_KWIN_WATCHER_JS, encoding="utf-8")
            self._kwin_script_path = script_path

            from dbus_fast import Message

            await bus.call(
                Message(
                    destination="org.kde.KWin",
                    path="/Scripting",
                    interface="org.kde.kwin.Scripting",
                    member="unloadScript",
                    signature="s",
                    body=[_KWIN_PLUGIN_NAME],
                )
            )
            await bus.call(
                Message(
                    destination="org.kde.KWin",
                    path="/Scripting",
                    interface="org.kde.kwin.Scripting",
                    member="loadScript",
                    signature="ss",
                    body=[str(script_path), _KWIN_PLUGIN_NAME],
                )
            )
            await bus.call(
                Message(
                    destination="org.kde.KWin",
                    path="/Scripting",
                    interface="org.kde.kwin.Scripting",
                    member="start",
                )
            )
            return True
        except Exception:
            return False

    async def stop_kwin_watcher(self) -> None:
        if self._kwin_bus is not None:
            try:
                from dbus_fast import Message

                await self._kwin_bus.call(
                    Message(
                        destination="org.kde.KWin",
                        path="/Scripting",
                        interface="org.kde.kwin.Scripting",
                        member="unloadScript",
                        signature="s",
                        body=[_KWIN_PLUGIN_NAME],
                    )
                )
            except Exception:
                pass
            self._kwin_bus = None
        if self._kwin_script_path is not None:
            try:
                self._kwin_script_path.unlink(missing_ok=True)
            except OSError:
                pass
            self._kwin_script_path = None

    async def detect(self) -> dict[str, Any]:
        if self.compositor == "kde":
            return dict(self._last_kwin_state)
        if self.compositor == "hyprland" and shutil.which("hyprctl"):
            rc, out, _ = await run_cmd_async(["hyprctl", "-j", "activewindow"], timeout=1.0)
            if rc == 0 and out.strip():
                try:
                    return self.parse_hyprland_window(json.loads(out))
                except ValueError:
                    pass
        elif self.compositor == "sway" and shutil.which("swaymsg"):
            rc, out, _ = await run_cmd_async(["swaymsg", "-t", "get_tree"], timeout=1.2)
            if rc == 0 and out.strip():
                try:
                    return self.parse_sway_tree(json.loads(out))
                except ValueError:
                    pass
        elif self.compositor == "niri" and shutil.which("niri"):
            rc, out, _ = await run_cmd_async(["niri", "msg", "-j", "focused-window"], timeout=1.0)
            if rc == 0 and out.strip():
                try:
                    return self.parse_niri_window(json.loads(out))
                except ValueError:
                    pass
        return {"maximized": False, "fullscreen": False, "appId": "", "supported": self.supported}

    @staticmethod
    def parse_hyprland_window(obj: dict[str, Any]) -> dict[str, Any]:
        app_id = str(obj.get("class") or obj.get("initialClass") or "").strip()
        if app_id.lower() == "reypanel":
            return {"maximized": False, "fullscreen": False, "appId": app_id, "supported": True}
        fs = int(obj.get("fullscreen") or 0)
        is_fullscreen = fs in (2, 3)
        is_maximized = fs == 1 or bool(obj.get("maximized", False))
        at = obj.get("at") or [99, 99]
        if not obj.get("floating", False) and isinstance(at, list) and len(at) >= 2 and int(at[1]) <= 12:
            is_maximized = True
        return {"maximized": is_maximized, "fullscreen": is_fullscreen, "appId": app_id, "supported": True}

    @classmethod
    def parse_sway_tree(cls, tree: dict[str, Any]) -> dict[str, Any]:
        node = cls._find_focused(tree)
        if not node:
            return {"maximized": False, "fullscreen": False, "appId": "", "supported": True}
        app_id = str(node.get("app_id") or node.get("name") or "").strip()
        fs_mode = int(node.get("fullscreen_mode") or 0)
        rect = node.get("rect") or {}
        is_max = (node.get("type") == "con" and int(rect.get("y", 99)) <= 12 and fs_mode == 0)
        return {"maximized": is_max, "fullscreen": fs_mode > 0, "appId": app_id, "supported": True}

    @classmethod
    def _find_focused(cls, node: dict[str, Any]) -> dict[str, Any] | None:
        if node.get("focused"):
            return node
        for child in list(node.get("nodes", [])) + list(node.get("floating_nodes", [])):
            res = cls._find_focused(child)
            if res is not None:
                return res
        return None

    @staticmethod
    def parse_niri_window(obj: dict[str, Any]) -> dict[str, Any]:
        app_id = str(obj.get("app_id") or "").strip()
        is_fs = bool(obj.get("is_fullscreen", False))
        is_max = bool(obj.get("is_maximized", False)) or (not bool(obj.get("is_floating", False)) and bool(app_id))
        return {"maximized": is_max, "fullscreen": is_fs, "appId": app_id, "supported": True}
