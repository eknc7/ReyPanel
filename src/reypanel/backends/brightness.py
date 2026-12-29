# SPDX-License-Identifier: MIT
"""Multi-monitor brightness backend: KDE ScreenBrightness, login1.SetBrightness, GNOME, and async debounced DDC/CI."""

from __future__ import annotations

import asyncio
import glob
import os
import shutil
from pathlib import Path
from typing import Any

from reypanel.core.cmd import run_cmd_async
from reypanel.core.config import ConfigManager

from .dbus_conn import DBusPool


class BrightnessBackend:
    """Manages internal and external display brightness without root permissions."""

    def __init__(self, dbus: DBusPool, config: ConfigManager, compositor: str) -> None:
        self.dbus = dbus
        self.config = config
        self.compositor = compositor
        self._ddc_tasks: dict[str, asyncio.Task[None]] = {}
        self._kde_max: dict[str, int] = {}

    def has_ddc_access(self) -> bool:
        if not shutil.which("ddcutil"):
            return False
        return any(os.access(p, os.R_OK | os.W_OK) for p in glob.glob("/dev/i2c-*"))

    def _list_sysfs_backlights(self) -> list[dict[str, Any]]:
        results: list[dict[str, Any]] = []
        base = Path("/sys/class/backlight")
        if not base.is_dir():
            return results
        for dev in sorted(base.iterdir()):
            try:
                cur = int((dev / "brightness").read_text(encoding="utf-8").strip())
                mx = max(1, int((dev / "max_brightness").read_text(encoding="utf-8").strip()))
                pct = max(0, min(100, round(cur * 100 / mx)))
                results.append(
                    {
                        "id": f"backlight:{dev.name}",
                        "output": dev.name,
                        "label": "Built-in Display",
                        "brightness": pct,
                        "maxBrightness": mx,
                        "backend": "login1",
                    }
                )
            except (OSError, ValueError):
                continue
        return results

    async def list_displays(self) -> list[dict[str, Any]]:
        """Discover brightness-capable displays via KDE D-Bus, GNOME GSD, or sysfs/login1."""
        if self.compositor == "kde":
            kde_list = await self._list_kde_displays()
            if kde_list:
                return kde_list
        if self.compositor == "gnome":
            gnome_list = await self._list_gnome_displays()
            if gnome_list:
                return gnome_list
        return self._list_sysfs_backlights()

    async def _list_kde_displays(self) -> list[dict[str, Any]]:
        bus = await self.dbus.session()
        if bus is None:
            return []
        try:
            intro = await bus.introspect("org.kde.ScreenBrightness", "/org/kde/ScreenBrightness")
            obj = bus.get_proxy_object("org.kde.ScreenBrightness", "/org/kde/ScreenBrightness", intro)
            props = obj.get_interface("org.freedesktop.DBus.Properties")
            names_v = await props.call_get("org.kde.ScreenBrightness", "DisplaysDBusNames")
            displays: list[dict[str, Any]] = []
            for dname in list(names_v.value):
                d_intro = await bus.introspect("org.kde.ScreenBrightness", f"/org/kde/ScreenBrightness/{dname}")
                d_obj = bus.get_proxy_object("org.kde.ScreenBrightness", f"/org/kde/ScreenBrightness/{dname}", d_intro)
                d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                all_p = await d_props.call_get_all("org.kde.ScreenBrightness.Display")
                label = str(all_p.get("Label", type("V", (), {"value": dname})()).value).strip()
                raw_b = int(all_p.get("Brightness", type("V", (), {"value": 10000})()).value)
                max_b = max(1, int(all_p.get("MaxBrightness", type("V", (), {"value": 10000})()).value))
                self._kde_max[dname] = max_b
                displays.append(
                    {
                        "id": str(dname),
                        "output": str(dname),
                        "label": label or str(dname),
                        "brightness": max(0, min(100, round(raw_b * 100 / max_b))),
                        "maxBrightness": max_b,
                        "backend": "kde-screenbrightness",
                    }
                )
            return displays
        except Exception:
            return []

    async def _list_gnome_displays(self) -> list[dict[str, Any]]:
        bus = await self.dbus.session()
        if bus is None:
            return []
        try:
            intro = await bus.introspect("org.gnome.SettingsDaemon.Power", "/org/gnome/SettingsDaemon/Power")
            obj = bus.get_proxy_object("org.gnome.SettingsDaemon.Power", "/org/gnome/SettingsDaemon/Power", intro)
            props = obj.get_interface("org.freedesktop.DBus.Properties")
            val = await props.call_get("org.gnome.SettingsDaemon.Power.Screen", "Brightness")
            pct = max(0, min(100, int(val.value)))
            return [{"id": "gnome:primary", "output": "primary", "label": "Display", "brightness": pct, "backend": "gnome-gsd"}]
        except Exception:
            return []

    async def set_brightness(self, display_id: str, percent: int, ddc_display_num: int = 1) -> dict[str, Any]:
        pct = max(5, min(100, int(round(float(percent)))))

        # 1. KDE org.kde.ScreenBrightness (keeps Plasma OSD/state synced)
        if self.compositor == "kde" and display_id and not display_id.startswith("backlight:"):
            if await self._set_kde_brightness(display_id, pct):
                return {"ok": True, "brightness": pct, "backend": "kde-screenbrightness"}

        # 2. GNOME GSD Power Screen
        if self.compositor == "gnome" and display_id.startswith("gnome:"):
            if await self._set_gnome_brightness(pct):
                return {"ok": True, "brightness": pct, "backend": "gnome-gsd"}

        # 3. Universal rootless org.freedesktop.login1.Session.SetBrightness for sysfs backlights
        dev_name = display_id.split(":", 1)[1] if display_id.startswith("backlight:") else ""
        if not dev_name:
            sysfs = self._list_sysfs_backlights()
            if sysfs:
                dev_name = sysfs[0]["output"]
        if dev_name:
            if await self._set_login1_brightness(dev_name, pct):
                return {"ok": True, "brightness": pct, "backend": "login1"}

        # 4. External monitor async + debounced DDC/CI (ddcutil-service D-Bus or ddcutil CLI)
        if self.has_ddc_access():
            self._schedule_debounced_ddc(display_id or str(ddc_display_num), ddc_display_num, pct)
            return {"ok": True, "brightness": pct, "backend": "ddc-debounced"}

        return {"ok": False, "brightness": pct, "reason": "no_brightness_backend"}

    async def _set_kde_brightness(self, display_id: str, pct: int) -> bool:
        bus = await self.dbus.session()
        if bus is None:
            return False
        try:
            max_b = self._kde_max.get(display_id, 10000)
            target = int(round(max_b * pct / 100.0))
            intro = await bus.introspect("org.kde.ScreenBrightness", f"/org/kde/ScreenBrightness/{display_id}")
            obj = bus.get_proxy_object("org.kde.ScreenBrightness", f"/org/kde/ScreenBrightness/{display_id}", intro)
            iface = obj.get_interface("org.kde.ScreenBrightness.Display")
            # flags=1 suppresses duplicate desktop OSD
            await iface.call_set_brightness(target, 1)
            return True
        except Exception:
            return False

    async def _set_gnome_brightness(self, pct: int) -> bool:
        bus = await self.dbus.session()
        if bus is None:
            return False
        try:
            from dbus_fast import Variant

            intro = await bus.introspect("org.gnome.SettingsDaemon.Power", "/org/gnome/SettingsDaemon/Power")
            obj = bus.get_proxy_object("org.gnome.SettingsDaemon.Power", "/org/gnome/SettingsDaemon/Power", intro)
            props = obj.get_interface("org.freedesktop.DBus.Properties")
            await props.call_set("org.gnome.SettingsDaemon.Power.Screen", "Brightness", Variant("i", pct))
            return True
        except Exception:
            return False

    async def _set_login1_brightness(self, backlight_name: str, pct: int) -> bool:
        bus = await self.dbus.system()
        if bus is None:
            return False
        try:
            mx_path = Path("/sys/class/backlight") / backlight_name / "max_brightness"
            mx = max(1, int(mx_path.read_text(encoding="utf-8").strip()))
            raw_val = max(1, int(round(mx * pct / 100.0)))
            intro = await bus.introspect("org.freedesktop.login1", "/org/freedesktop/login1/session/auto")
            obj = bus.get_proxy_object("org.freedesktop.login1", "/org/freedesktop/login1/session/auto", intro)
            iface = obj.get_interface("org.freedesktop.login1.Session")
            await iface.call_set_brightness("backlight", backlight_name, raw_val)
            return True
        except Exception:
            return False

    def _schedule_debounced_ddc(self, key: str, display_num: int, pct: int) -> None:
        prev = self._ddc_tasks.get(key)
        if prev and not prev.done():
            prev.cancel()
        delay_sec = max(0.05, int(self.config.get("display", "ddc_debounce_ms", 200)) / 1000.0)

        async def _worker() -> None:
            try:
                await asyncio.sleep(delay_sec)
                # Try ddcutil-service D-Bus first
                bus = await self.dbus.session()
                if bus is not None:
                    try:
                        intro = await bus.introspect("com.ddcutil.DdcutilService", "/com/ddcutil/DdcutilObject")
                        obj = bus.get_proxy_object("com.ddcutil.DdcutilService", "/com/ddcutil/DdcutilObject", intro)
                        iface = obj.get_interface("com.ddcutil.DdcutilInterface")
                        await iface.call_set_vcp(display_num, "", 0x10, pct, 0)
                        return
                    except Exception:
                        pass
                # Fallback: async ddcutil CLI with LC_ALL=C
                await run_cmd_async(["ddcutil", "--display", str(display_num), "setvcp", "10", str(pct)], timeout=4.0)
            except asyncio.CancelledError:
                pass

        self._ddc_tasks[key] = asyncio.create_task(_worker())
