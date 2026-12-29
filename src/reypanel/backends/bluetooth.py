# SPDX-License-Identifier: MIT
"""Async BlueZ + org.bluez.Battery1 + org.freedesktop.UPower.Device backend."""

from __future__ import annotations

import asyncio
from typing import Any

from .dbus_conn import DBusPool

BLUEZ_SERVICE = "org.bluez"
UPOWER_SERVICE = "org.freedesktop.UPower"
UPOWER_PATH = "/org/freedesktop/UPower"
# UPower Device Type enum: 2=Battery, 5=Mouse, 6=Keyboard, 12=GamingInput, 17=Headphones, 18=Headset, 19=Speakers
_PERIPHERAL_UPOWER_TYPES = {5, 6, 12, 17, 18, 19, 21}


_UPOWER_STATE_MAP: dict[int, str] = {
    1: "charging",
    2: "discharging",
    3: "empty",
    4: "fully-charged",
    5: "pending-charge",
    6: "pending-discharge",
}


class BluetoothAndBatteryBackend:
    """Directly queries BlueZ and UPower over system D-Bus; distinguishes laptop vs peripheral batteries."""

    def __init__(self, dbus: DBusPool) -> None:
        self.dbus = dbus

    async def get_upower_info(self) -> tuple[int | None, dict[str, Any], list[dict[str, Any]]]:
        """Returns (system_battery_percent_or_None, battery_details_dict, peripheral_batteries_list)."""
        bus = await self.dbus.system()
        empty_bat: dict[str, Any] = {
            "present": False,
            "percentage": -1,
            "state": "unknown",
            "charging": False,
            "powerWatts": 0.0,
            "energyWh": 0.0,
            "energyFullWh": 0.0,
            "energyDesignWh": 0.0,
            "healthPercent": 0.0,
            "voltage": 0.0,
            "chargeCycles": -1,
            "timeToEmptySec": 0,
            "timeToFullSec": 0,
            "vendor": "",
            "model": "",
        }
        if bus is None:
            return None, empty_bat, []
        system_bat: int | None = None
        bat_details = dict(empty_bat)
        peripherals: list[dict[str, Any]] = []
        try:
            intro = await bus.introspect(UPOWER_SERVICE, UPOWER_PATH)
            obj = bus.get_proxy_object(UPOWER_SERVICE, UPOWER_PATH, intro)
            iface = obj.get_interface(UPOWER_SERVICE)
            dev_paths = await iface.call_enumerate_devices()
            for dp in dev_paths:
                try:
                    d_intro = await bus.introspect(UPOWER_SERVICE, dp)
                    d_obj = bus.get_proxy_object(UPOWER_SERVICE, dp, d_intro)
                    props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                    all_p = await props.call_get_all("org.freedesktop.UPower.Device")
                    dtype = int(all_p.get("Type", type("V", (), {"value": 0})()).value)
                    power_supply = bool(all_p.get("PowerSupply", type("V", (), {"value": False})()).value)
                    is_present = bool(all_p.get("IsPresent", type("V", (), {"value": True})()).value)
                    pct = round(float(all_p.get("Percentage", type("V", (), {"value": -1})()).value))
                    model = str(all_p.get("Model", type("V", (), {"value": ""})()).value).strip()
                    if pct < 0 or not is_present:
                        continue
                    if dtype == 2 and power_supply and system_bat is None:
                        system_bat = pct
                        st_code = int(all_p.get("State", type("V", (), {"value": 0})()).value)
                        st_name = _UPOWER_STATE_MAP.get(st_code, "unknown")
                        bat_details = {
                            "present": True,
                            "percentage": pct,
                            "state": st_name,
                            "charging": st_code in (1, 4, 5),
                            "powerWatts": round(float(all_p.get("EnergyRate", type("V", (), {"value": 0.0})()).value), 1),
                            "energyWh": round(float(all_p.get("Energy", type("V", (), {"value": 0.0})()).value), 1),
                            "energyFullWh": round(float(all_p.get("EnergyFull", type("V", (), {"value": 0.0})()).value), 1),
                            "energyDesignWh": round(float(all_p.get("EnergyFullDesign", type("V", (), {"value": 0.0})()).value), 1),
                            "healthPercent": round(float(all_p.get("Capacity", type("V", (), {"value": 0.0})()).value), 1),
                            "voltage": round(float(all_p.get("Voltage", type("V", (), {"value": 0.0})()).value), 2),
                            "chargeCycles": int(all_p.get("ChargeCycles", type("V", (), {"value": -1})()).value),
                            "timeToEmptySec": int(all_p.get("TimeToEmpty", type("V", (), {"value": 0})()).value),
                            "timeToFullSec": int(all_p.get("TimeToFull", type("V", (), {"value": 0})()).value),
                            "vendor": str(all_p.get("Vendor", type("V", (), {"value": ""})()).value).strip(),
                            "model": model,
                        }
                    elif dtype in _PERIPHERAL_UPOWER_TYPES or (not power_supply and model):
                        kind = "headset" if dtype in (17, 18, 19) else ("keyboard" if dtype == 6 else "mouse")
                        peripherals.append({"name": model or "Device", "percent": pct, "kind": kind})
                except Exception:
                    continue
        except Exception:
            pass
        return system_bat, bat_details, peripherals

    async def get_upower_batteries(self) -> tuple[int | None, list[dict[str, Any]]]:
        """Returns (system_laptop_battery_percent_or_None, peripheral_batteries_list)."""
        system_bat, _details, peripherals = await self.get_upower_info()
        return system_bat, peripherals

    async def get_bluetooth_state(self) -> dict[str, Any]:
        bus = await self.dbus.system()
        system_bat, bat_details, upower_periphs = await self.get_upower_info()
        if bus is None:
            return {
                "available": False,
                "powered": False,
                "devices": [],
                "peripherals": upower_periphs,
                "systemBattery": system_bat,
                "batteryDetails": bat_details,
            }

        try:
            intro = await bus.introspect(BLUEZ_SERVICE, "/")
            obj = bus.get_proxy_object(BLUEZ_SERVICE, "/", intro)
            om = obj.get_interface("org.freedesktop.DBus.ObjectManager")
            managed = await om.call_get_managed_objects()
        except Exception:
            return {
                "available": False,
                "powered": False,
                "devices": [],
                "peripherals": upower_periphs,
                "systemBattery": system_bat,
                "batteryDetails": bat_details,
            }

        adapter_path: str | None = None
        powered = False
        devices: list[dict[str, Any]] = []
        upower_by_name = {p["name"].lower(): p["percent"] for p in upower_periphs}
        merged_periphs: dict[str, dict[str, Any]] = {p["name"].lower(): dict(p) for p in upower_periphs}

        for path, ifaces in managed.items():
            if "org.bluez.Adapter1" in ifaces and adapter_path is None:
                adapter_path = path
                powered = bool(ifaces["org.bluez.Adapter1"].get("Powered", type("V", (), {"value": False})()).value)
            if "org.bluez.Device1" in ifaces:
                dev = ifaces["org.bluez.Device1"]
                addr = str(dev.get("Address", type("V", (), {"value": ""})()).value).upper()
                name = str(dev.get("Alias", dev.get("Name", type("V", (), {"value": addr})())).value).strip()
                connected = bool(dev.get("Connected", type("V", (), {"value": False})()).value)
                paired = bool(dev.get("Paired", type("V", (), {"value": False})()).value)
                icon = str(dev.get("Icon", type("V", (), {"value": ""})()).value).lower()
                raw_uuids = dev.get("UUIDs", type("V", (), {"value": []})()).value or []
                uuids_low = [str(u).lower() for u in raw_uuids]
                if not addr or (not paired and not connected):
                    continue

                # Prefer org.bluez.Battery1, fallback to UPower Device match
                bat: int | None = None
                if "org.bluez.Battery1" in ifaces:
                    b_val = ifaces["org.bluez.Battery1"].get("Percentage")
                    if b_val is not None:
                        bat = int(b_val.value)
                if bat is None:
                    n_low = name.lower()
                    for un, up in upower_by_name.items():
                        if un in n_low or n_low in un:
                            bat = up
                            break

                has_audio_uuid = any(u.startswith(("0000110b-", "00001108-", "0000111e-", "0000110d-")) for u in uuids_low)
                is_audio = has_audio_uuid or ("audio" in icon) or ("head" in icon) or ("speaker" in icon)
                if is_audio:
                    kind = "headset"
                elif "keyboard" in icon:
                    kind = "keyboard"
                elif "gaming" in icon:
                    kind = "gamepad"
                elif "mouse" in icon:
                    kind = "mouse"
                else:
                    kind = "device"
                devices.append(
                    {
                        "path": path,
                        "mac": addr,
                        "name": name or addr,
                        "connected": connected,
                        "battery": bat,
                        "kind": kind,
                        "isAudio": is_audio,
                    }
                )
                if connected and bat is not None:
                    merged_periphs[name.lower()] = {"name": name, "percent": bat, "kind": kind}

        devices.sort(key=lambda d: (0 if d["connected"] else 1, d["name"].lower()))
        periph_list = sorted(merged_periphs.values(), key=lambda x: 0 if x["kind"] == "headset" else 1)
        return {
            "available": adapter_path is not None,
            "adapterPath": adapter_path or "",
            "powered": powered,
            "devices": devices,
            "peripherals": periph_list,
            "systemBattery": system_bat,
            "batteryDetails": bat_details,
        }

    async def set_powered(self, powered: bool) -> dict[str, Any]:
        st = await self.get_bluetooth_state()
        adapter_path = st.get("adapterPath")
        if not adapter_path:
            return {"ok": False, "powered": False}
        bus = await self.dbus.system()
        if bus is None:
            return {"ok": False, "powered": False}
        try:
            from dbus_fast import Variant

            intro = await bus.introspect(BLUEZ_SERVICE, adapter_path)
            obj = bus.get_proxy_object(BLUEZ_SERVICE, adapter_path, intro)
            props = obj.get_interface("org.freedesktop.DBus.Properties")
            await props.call_set("org.bluez.Adapter1", "Powered", Variant("b", bool(powered)))
            return {"ok": True, "powered": bool(powered)}
        except Exception as exc:
            return {"ok": False, "powered": not powered, "error": str(exc)}

    async def toggle_device(self, mac: str, connect: bool) -> dict[str, Any]:
        st = await self.get_bluetooth_state()
        target = next((d for d in st["devices"] if d["mac"].upper() == mac.upper()), None)
        if not target:
            return {"ok": False, "devices": st["devices"], "powered": st["powered"]}
        bus = await self.dbus.system()
        if bus is None:
            return {"ok": False, "devices": st["devices"], "powered": st["powered"]}
        try:
            intro = await bus.introspect(BLUEZ_SERVICE, target["path"])
            obj = bus.get_proxy_object(BLUEZ_SERVICE, target["path"], intro)
            iface = obj.get_interface("org.bluez.Device1")
            if connect:
                await asyncio.wait_for(iface.call_connect(), timeout=12.0)
            else:
                await asyncio.wait_for(iface.call_disconnect(), timeout=6.0)
            updated = await self.get_bluetooth_state()
            updated["ok"] = True
            return updated
        except Exception as exc:
            updated = await self.get_bluetooth_state()
            updated["ok"] = False
            updated["error"] = str(exc)
            return updated

    async def scan(self, duration_sec: float = 4.0) -> dict[str, Any]:
        st = await self.get_bluetooth_state()
        adapter_path = st.get("adapterPath")
        bus = await self.dbus.system()
        if not adapter_path or bus is None:
            return st
        try:
            intro = await bus.introspect(BLUEZ_SERVICE, adapter_path)
            obj = bus.get_proxy_object(BLUEZ_SERVICE, adapter_path, intro)
            iface = obj.get_interface("org.bluez.Adapter1")
            await iface.call_start_discovery()
            await asyncio.sleep(duration_sec)
            try:
                await iface.call_stop_discovery()
            except Exception:
                pass
        except Exception:
            pass
        return await self.get_bluetooth_state()
