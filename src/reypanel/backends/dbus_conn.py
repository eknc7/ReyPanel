# SPDX-License-Identifier: MIT
"""Shared async dbus-fast session and system bus connection helper."""

from __future__ import annotations

from typing import Any


class DBusPool:
    """Lazily connects and caches async dbus-fast session and system buses."""

    def __init__(self) -> None:
        self._session: Any = None
        self._system: Any = None

    async def session(self) -> Any | None:
        if self._session is not None and self._session.connected:
            return self._session
        try:
            from dbus_fast import BusType
            from dbus_fast.aio import MessageBus

            self._session = await MessageBus(bus_type=BusType.SESSION).connect()
            return self._session
        except Exception:
            self._session = None
            return None

    async def system(self) -> Any | None:
        if self._system is not None and self._system.connected:
            return self._system
        try:
            from dbus_fast import BusType
            from dbus_fast.aio import MessageBus

            self._system = await MessageBus(bus_type=BusType.SYSTEM).connect()
            return self._system
        except Exception:
            self._system = None
            return None

    async def name_has_owner(self, bus_kind: str, name: str) -> bool:
        bus = await (self.session() if bus_kind == "session" else self.system())
        if bus is None:
            return False
        try:
            intro = await bus.introspect("org.freedesktop.DBus", "/org/freedesktop/DBus")
            obj = bus.get_proxy_object("org.freedesktop.DBus", "/org/freedesktop/DBus", intro)
            iface = obj.get_interface("org.freedesktop.DBus")
            return bool(await iface.call_name_has_owner(name))
        except Exception:
            return False

    def close(self) -> None:
        for b in (self._session, self._system):
            if b is not None:
                try:
                    b.disconnect()
                except Exception:
                    pass
        self._session = None
        self._system = None
