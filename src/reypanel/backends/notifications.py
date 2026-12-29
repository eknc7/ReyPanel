# SPDX-License-Identifier: MIT
"""Opt-in org.freedesktop.Notifications daemon with conflict detection (Dunst, Mako, SwayNC, KDE, GNOME)."""

from __future__ import annotations

from pathlib import Path
from typing import Any, Callable

from reypanel.core.config import ConfigManager

from .dbus_conn import DBusPool

NOTIF_BUS_NAME = "org.freedesktop.Notifications"
NOTIF_OBJ_PATH = "/org/freedesktop/Notifications"


def identify_owner_process(pid: int) -> str:
    """Resolve PID to a human-readable notification daemon name."""
    try:
        comm = Path(f"/proc/{pid}/comm").read_text(encoding="utf-8", errors="ignore").strip()
        low = comm.lower()
        if "plasmashell" in low:
            return "KDE Plasma"
        if "gnome-shell" in low:
            return "GNOME Shell"
        if "swaync" in low:
            return "SwayNC"
        if "dunst" in low:
            return "Dunst"
        if "mako" in low:
            return "Mako"
        if "xfce4-notifyd" in low:
            return "Xfce"
        if "cosmic" in low:
            return "COSMIC"
        return comm or f"pid:{pid}"
    except OSError:
        return f"pid:{pid}"


class NotificationsBackend:
    """Never hijacks org.freedesktop.Notifications; strictly opt-in with conflict detection."""

    def __init__(self, dbus: DBusPool, config: ConfigManager, on_update: Callable[[], None] | None = None) -> None:
        self.dbus = dbus
        self.config = config
        self._on_update = on_update
        self._items: list[dict[str, Any]] = []
        self._next_id: int = 1
        self.daemon_active: bool = False
        self.owner_name: str = ""
        self._exported: bool = False

    async def detect_owner(self) -> str:
        bus = await self.dbus.session()
        if bus is None:
            return ""
        try:
            intro = await bus.introspect("org.freedesktop.DBus", "/org/freedesktop/DBus")
            obj = bus.get_proxy_object("org.freedesktop.DBus", "/org/freedesktop/DBus", intro)
            iface = obj.get_interface("org.freedesktop.DBus")
            has_owner = bool(await iface.call_name_has_owner(NOTIF_BUS_NAME))
            if not has_owner:
                self.owner_name = ""
                return ""
            unique = str(await iface.call_get_name_owner(NOTIF_BUS_NAME))
            pid = int(await iface.call_get_connection_unix_process_id(unique))
            self.owner_name = identify_owner_process(pid)
            return self.owner_name
        except Exception:
            return ""

    async def initialize(self) -> dict[str, Any]:
        """Start notification server ONLY if opt-in act_as_daemon=true AND no conflicting daemon owns the bus name."""
        owner = await self.detect_owner()
        self.owner_name = owner
        act_as_daemon = bool(self.config.get("notifications", "act_as_daemon", False))
        if not act_as_daemon:
            self.daemon_active = False
            return self.get_state()

        if owner:
            # Conflict detected: refuse to steal org.freedesktop.Notifications from Dunst/Mako/SwayNC/KDE/GNOME
            self.daemon_active = False
            return self.get_state()

        bus = await self.dbus.session()
        if bus is None:
            self.daemon_active = False
            return self.get_state()

        try:
            from dbus_fast.service import ServiceInterface, method, signal as dbus_signal

            backend_ref = self

            class _FdoNotifications(ServiceInterface):
                def __init__(self) -> None:
                    super().__init__(NOTIF_BUS_NAME)

                @method()
                def GetCapabilities(self) -> "as":
                    return ["body", "persistence"]

                @method()
                def GetServerInformation(self) -> "ssss":
                    return ["ReyPanel", "ReyPanel", "0.1.0", "1.2"]

                @method()
                def Notify(
                    self,
                    app_name: "s",
                    replaces_id: "u",
                    app_icon: "s",
                    summary: "s",
                    body: "s",
                    actions: "as",
                    hints: "a{sv}",
                    expire_timeout: "i",
                ) -> "u":
                    nid = backend_ref._record_notification(app_name, replaces_id, summary, body)
                    return nid

                @method()
                def CloseNotification(self, nid: "u") -> "":
                    backend_ref.dismiss(int(nid))
                    self.NotificationClosed(int(nid), 3)

                @dbus_signal()
                def NotificationClosed(self, nid: "u", reason: "u") -> "uu":
                    return [nid, reason]

            if not self._exported:
                bus.export(NOTIF_OBJ_PATH, _FdoNotifications())
                self._exported = True
            await bus.request_name(NOTIF_BUS_NAME)
            self.daemon_active = True
            self.owner_name = "ReyPanel"
        except Exception:
            self.daemon_active = False

        return self.get_state()

    def _record_notification(self, app_name: str, replaces_id: int, summary: str, body: str) -> int:
        max_hist = int(self.config.get("notifications", "max_history", 25))
        nid = int(replaces_id) if replaces_id > 0 else self._next_id
        if replaces_id == 0:
            self._next_id += 1
        self._items = [it for it in self._items if it["id"] != nid]
        self._items.insert(
            0,
            {
                "id": nid,
                "appName": str(app_name or "System"),
                "summary": str(summary or ""),
                "body": str(body or ""),
            },
        )
        self._items = self._items[:max_hist]
        if self._on_update:
            self._on_update()
        return nid

    def dismiss(self, nid: int) -> dict[str, Any]:
        self._items = [it for it in self._items if it["id"] != int(nid)]
        return self.get_state()

    def clear_all(self) -> dict[str, Any]:
        self._items = []
        return self.get_state()

    def get_state(self) -> dict[str, Any]:
        return {
            "daemonActive": self.daemon_active,
            "owner": self.owner_name,
            "items": list(self._items),
        }
