# SPDX-License-Identifier: MIT
"""Power profiles backend via org.freedesktop.UPower.PowerProfiles (tuned-ppd & power-profiles-daemon compatible)."""

from __future__ import annotations

from typing import Any

from .dbus_conn import DBusPool

_BUS_CANDIDATES = (
    ("org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles"),
    ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles", "net.hadess.PowerProfiles"),
)


class PowerProfilesBackend:
    """Directly uses UPower.PowerProfiles / net.hadess.PowerProfiles D-Bus (never requires powerprofilesctl)."""

    def __init__(self, dbus: DBusPool) -> None:
        self.dbus = dbus
        self._active_target: tuple[str, str, str] | None = None

    async def _resolve(self) -> tuple[Any, str, str, str] | None:
        bus = await self.dbus.system()
        if bus is None:
            return None
        targets = (self._active_target,) if self._active_target else _BUS_CANDIDATES
        for svc, path, iface in targets:
            try:
                intro = await bus.introspect(svc, path)
                obj = bus.get_proxy_object(svc, path, intro)
                self._active_target = (svc, path, iface)
                return obj, svc, path, iface
            except Exception:
                continue
        self._active_target = None
        return None

    async def get_status(self) -> dict[str, Any]:
        resolved = await self._resolve()
        if resolved is None:
            return {"available": False, "activeProfile": "balanced", "profiles": []}
        obj, _svc, _path, iface = resolved
        try:
            props = obj.get_interface("org.freedesktop.DBus.Properties")
            active_v = await props.call_get(iface, "ActiveProfile")
            profiles_v = await props.call_get(iface, "Profiles")
            profiles: list[str] = []
            for entry in list(profiles_v.value):
                if isinstance(entry, dict) and "Profile" in entry:
                    profiles.append(str(entry["Profile"].value))
            return {
                "available": True,
                "activeProfile": str(active_v.value),
                "profiles": profiles or ["balanced"],
            }
        except Exception:
            return {"available": False, "activeProfile": "balanced", "profiles": []}

    async def set_profile(self, profile: str) -> dict[str, Any]:
        resolved = await self._resolve()
        if resolved is None:
            return {"ok": False, "available": False, "powerProfile": "balanced"}
        obj, _svc, _path, iface = resolved
        try:
            from dbus_fast import Variant

            props = obj.get_interface("org.freedesktop.DBus.Properties")
            await props.call_set(iface, "ActiveProfile", Variant("s", profile))
            return {"ok": True, "available": True, "powerProfile": profile}
        except Exception as exc:
            return {"ok": False, "available": True, "powerProfile": profile, "error": str(exc)}

    async def cycle_profile(self) -> dict[str, Any]:
        st = await self.get_status()
        if not st["available"]:
            return {"ok": False, "available": False, "powerProfile": "balanced"}
        order = ["power-saver", "balanced", "performance"]
        avail = [p for p in order if p in st["profiles"]] or st["profiles"] or ["balanced"]
        cur = st["activeProfile"]
        nxt = avail[(avail.index(cur) + 1) % len(avail)] if cur in avail else avail[0]
        return await self.set_profile(nxt)
