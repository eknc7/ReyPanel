# SPDX-License-Identifier: MIT
"""Async NetworkManager D-Bus backend (+ optional iwd) with zero CLI password leaks."""

from __future__ import annotations

import ipaddress
import shutil
import time
import uuid
from pathlib import Path
from typing import Any

from reypanel.core.cmd import run_cmd_async
from reypanel.core.qr import encode_qr_matrix, escape_wifi_qr

from .dbus_conn import DBusPool

NM_SERVICE = "org.freedesktop.NetworkManager"
NM_PATH = "/org/freedesktop/NetworkManager"
NM_DEVICE_TYPE_ETHERNET = 1
NM_DEVICE_TYPE_WIFI = 2


def _freq_to_channel(freq_mhz: int) -> int:
    if freq_mhz <= 0:
        return 0
    if freq_mhz == 2484:
        return 14
    if 2412 <= freq_mhz <= 2472:
        return (freq_mhz - 2407) // 5
    if 5000 <= freq_mhz <= 5900:
        return (freq_mhz - 5000) // 5
    if 5955 <= freq_mhz <= 7115:
        return (freq_mhz - 5950) // 5
    return 0


def _parse_security_label(flags: int, wpa_flags: int, rsn_flags: int) -> str:
    # NM80211ApSecurityFlags: KEY_MGMT_PSK=0x100, KEY_MGMT_802_1X=0x200, KEY_MGMT_SAE=0x400
    has_sae = bool(rsn_flags & 0x400)
    has_rsn_psk = bool(rsn_flags & 0x100)
    has_eap = bool((rsn_flags | wpa_flags) & 0x200)
    has_wpa_psk = bool(wpa_flags & 0x100)
    if has_sae and has_rsn_psk:
        return "WPA2/WPA3"
    if has_sae:
        return "WPA3-SAE"
    if has_eap:
        return "WPA2-Enterprise"
    if has_rsn_psk:
        return "WPA2-PSK"
    if has_wpa_psk:
        return "WPA-PSK"
    if flags & 0x1:
        return "WEP"
    return "Open"


def _prefix_to_netmask(prefix: int) -> str:
    try:
        return str(ipaddress.IPv4Network(f"0.0.0.0/{int(prefix)}").netmask)
    except Exception:
        return ""


def _read_iface_counters(iface: str) -> tuple[int, int] | None:
    if not iface or "/" in iface or ".." in iface:
        return None
    base = Path("/sys/class/net") / iface / "statistics"
    try:
        rx = int((base / "rx_bytes").read_text(encoding="utf-8").strip())
        tx = int((base / "tx_bytes").read_text(encoding="utf-8").strip())
        return rx, tx
    except OSError:
        return None


class NetworkBackend:
    """Direct D-Bus NetworkManager client with full connection details, speed, QR share, and iwd fallback."""

    def __init__(self, dbus: DBusPool) -> None:
        self.dbus = dbus
        self._last_net_sample: dict[str, tuple[float, int, int]] = {}

    async def _get_nm_root(self) -> tuple[Any, Any] | None:
        bus = await self.dbus.system()
        if bus is None:
            return None
        try:
            intro = await bus.introspect(NM_SERVICE, NM_PATH)
            obj = bus.get_proxy_object(NM_SERVICE, NM_PATH, intro)
            return bus, obj
        except Exception:
            return None

    async def _find_devices(self, bus: Any, nm_obj: Any) -> tuple[str | None, bool]:
        """Returns (first_wifi_device_path, wired_connected)."""
        nm_iface = nm_obj.get_interface(NM_SERVICE)
        dev_paths = await nm_iface.call_get_all_devices()
        wifi_path: str | None = None
        wired_connected = False
        for dp in dev_paths:
            try:
                d_intro = await bus.introspect(NM_SERVICE, dp)
                d_obj = bus.get_proxy_object(NM_SERVICE, dp, d_intro)
                props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                dtype = int((await props.call_get("org.freedesktop.NetworkManager.Device", "DeviceType")).value)
                state = int((await props.call_get("org.freedesktop.NetworkManager.Device", "State")).value)
                if dtype == NM_DEVICE_TYPE_WIFI and wifi_path is None:
                    wifi_path = dp
                elif dtype == NM_DEVICE_TYPE_ETHERNET and state == 100:
                    wired_connected = True
            except Exception:
                continue
        return wifi_path, wired_connected

    async def get_summary(self) -> dict[str, Any]:
        root = await self._get_nm_root()
        if root is None:
            return await self._iwd_summary()
        bus, nm_obj = root
        try:
            props = nm_obj.get_interface("org.freedesktop.DBus.Properties")
            wifi_enabled = bool((await props.call_get(NM_SERVICE, "WirelessEnabled")).value)
            wifi_path, wired_connected = await self._find_devices(bus, nm_obj)
            if wifi_path is None:
                return {
                    "wifiAvailable": False,
                    "wifiEnabled": False,
                    "wifiSsid": "",
                    "wiredConnected": wired_connected,
                }
            active_ssid = ""
            if wifi_enabled:
                d_intro = await bus.introspect(NM_SERVICE, wifi_path)
                d_obj = bus.get_proxy_object(NM_SERVICE, wifi_path, d_intro)
                d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                ap_path = str((await d_props.call_get("org.freedesktop.NetworkManager.Device.Wireless", "ActiveAccessPoint")).value)
                if ap_path and ap_path != "/":
                    ap_intro = await bus.introspect(NM_SERVICE, ap_path)
                    ap_obj = bus.get_proxy_object(NM_SERVICE, ap_path, ap_intro)
                    ap_props = ap_obj.get_interface("org.freedesktop.DBus.Properties")
                    ssid_bytes = bytes((await ap_props.call_get("org.freedesktop.NetworkManager.AccessPoint", "Ssid")).value)
                    active_ssid = ssid_bytes.decode("utf-8", errors="replace")
            return {
                "wifiAvailable": True,
                "wifiEnabled": wifi_enabled,
                "wifiSsid": active_ssid,
                "wiredConnected": wired_connected,
            }
        except Exception:
            return {"wifiAvailable": False, "wifiEnabled": False, "wifiSsid": "", "wiredConnected": False}

    async def set_wifi_enabled(self, enabled: bool) -> dict[str, Any]:
        root = await self._get_nm_root()
        if root is None:
            return {"ok": False, "wifiEnabled": False}
        _bus, nm_obj = root
        try:
            from dbus_fast import Variant

            props = nm_obj.get_interface("org.freedesktop.DBus.Properties")
            await props.call_set(NM_SERVICE, "WirelessEnabled", Variant("b", bool(enabled)))
            return {"ok": True, "wifiEnabled": bool(enabled)}
        except Exception as exc:
            return {"ok": False, "wifiEnabled": not enabled, "error": str(exc)}

    async def _saved_wifi_connections(self, bus: Any) -> dict[str, str]:
        """Map saved Wi-Fi SSID -> NM connection D-Bus object path."""
        saved: dict[str, str] = {}
        try:
            s_intro = await bus.introspect(NM_SERVICE, "/org/freedesktop/NetworkManager/Settings")
            s_obj = bus.get_proxy_object(NM_SERVICE, "/org/freedesktop/NetworkManager/Settings", s_intro)
            s_iface = s_obj.get_interface("org.freedesktop.NetworkManager.Settings")
            for cpath in await s_iface.call_list_connections():
                try:
                    c_intro = await bus.introspect(NM_SERVICE, cpath)
                    c_obj = bus.get_proxy_object(NM_SERVICE, cpath, c_intro)
                    c_iface = c_obj.get_interface("org.freedesktop.NetworkManager.Settings.Connection")
                    settings = await c_iface.call_get_settings()
                    wifi_sec = settings.get("802-11-wireless")
                    if wifi_sec and "ssid" in wifi_sec:
                        ssid = bytes(wifi_sec["ssid"].value).decode("utf-8", errors="replace")
                        if ssid:
                            saved[ssid] = cpath
                except Exception:
                    continue
        except Exception:
            pass
        return saved

    async def list_wifi(self, rescan: bool = False) -> dict[str, Any]:
        root = await self._get_nm_root()
        if root is None:
            return {"available": False, "enabled": False, "networks": []}
        bus, nm_obj = root
        try:
            props = nm_obj.get_interface("org.freedesktop.DBus.Properties")
            enabled = bool((await props.call_get(NM_SERVICE, "WirelessEnabled")).value)
            wifi_path, _ = await self._find_devices(bus, nm_obj)
            if wifi_path is None:
                return {"available": False, "enabled": False, "networks": []}

            d_intro = await bus.introspect(NM_SERVICE, wifi_path)
            d_obj = bus.get_proxy_object(NM_SERVICE, wifi_path, d_intro)
            w_iface = d_obj.get_interface("org.freedesktop.NetworkManager.Device.Wireless")
            d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")

            if rescan and enabled:
                try:
                    await w_iface.call_request_scan({})
                except Exception:
                    pass

            active_ap = str((await d_props.call_get("org.freedesktop.NetworkManager.Device.Wireless", "ActiveAccessPoint")).value)
            saved_map = await self._saved_wifi_connections(bus)

            seen: dict[str, dict[str, Any]] = {}
            if enabled:
                for ap_path in await w_iface.call_get_all_access_points():
                    try:
                        ap_intro = await bus.introspect(NM_SERVICE, ap_path)
                        ap_obj = bus.get_proxy_object(NM_SERVICE, ap_path, ap_intro)
                        ap_props = ap_obj.get_interface("org.freedesktop.DBus.Properties")
                        ap_all = await ap_props.call_get_all("org.freedesktop.NetworkManager.AccessPoint")
                        ssid = bytes(ap_all["Ssid"].value).decode("utf-8", errors="replace").strip()
                        if not ssid:
                            continue
                        strength = int(ap_all["Strength"].value)
                        flags = int(ap_all.get("Flags", type("V", (), {"value": 0})()).value)
                        wpa_flags = int(ap_all.get("WpaFlags", type("V", (), {"value": 0})()).value)
                        rsn_flags = int(ap_all.get("RsnFlags", type("V", (), {"value": 0})()).value)
                        secured = (flags != 0) or (wpa_flags != 0) or (rsn_flags != 0)
                        connected = ap_path == active_ap
                        if ssid not in seen or connected or strength > seen[ssid]["signal"]:
                            seen[ssid] = {
                                "ssid": ssid,
                                "connected": connected,
                                "signal": strength,
                                "secured": secured,
                                "saved": ssid in saved_map,
                                "apPath": ap_path,
                            }
                    except Exception:
                        continue

            networks = list(seen.values())
            networks.sort(key=lambda x: (0 if x["connected"] else (1 if x["saved"] else 2), -x["signal"]))
            return {"available": True, "enabled": enabled, "networks": networks[:16]}
        except Exception:
            return {"available": False, "enabled": False, "networks": []}

    async def connect_wifi(self, ssid: str, password: str = "") -> dict[str, Any]:
        """Connects strictly via NetworkManager D-Bus AddAndActivateConnection (zero CLI password args)."""
        root = await self._get_nm_root()
        if root is None:
            return {"ok": False, "error": "networkmanager_unavailable"}
        bus, nm_obj = root
        try:
            from dbus_fast import Variant

            wifi_path, _ = await self._find_devices(bus, nm_obj)
            if not wifi_path:
                return {"ok": False, "error": "no_wifi_device"}
            nm_iface = nm_obj.get_interface(NM_SERVICE)

            saved_map = await self._saved_wifi_connections(bus)
            if not password and ssid in saved_map:
                await nm_iface.call_activate_connection(saved_map[ssid], wifi_path, "/")
                res = await self.list_wifi(False)
                res["ok"] = True
                return res

            # Build secure D-Bus connection settings dictionary (transmitted over D-Bus, never argv)
            conn_settings: dict[str, dict[str, Variant]] = {
                "connection": {
                    "id": Variant("s", ssid),
                    "type": Variant("s", "802-11-wireless"),
                    "uuid": Variant("s", str(uuid.uuid4())),
                },
                "802-11-wireless": {
                    "ssid": Variant("ay", ssid.encode("utf-8")),
                    "mode": Variant("s", "infrastructure"),
                },
            }
            if password:
                conn_settings["802-11-wireless-security"] = {
                    "key-mgmt": Variant("s", "wpa-psk"),
                    "psk": Variant("s", password),
                }

            await nm_iface.call_add_and_activate_connection(conn_settings, wifi_path, "/")
            res = await self.list_wifi(False)
            res["ok"] = True
            return res
        except Exception as exc:
            res = await self.list_wifi(False)
            res["ok"] = False
            res["error"] = str(exc)
            return res

    async def disconnect_wifi(self, ssid: str) -> dict[str, Any]:
        root = await self._get_nm_root()
        if root is None:
            return {"ok": False}
        bus, nm_obj = root
        try:
            props = nm_obj.get_interface("org.freedesktop.DBus.Properties")
            nm_iface = nm_obj.get_interface(NM_SERVICE)
            active_paths = list((await props.call_get(NM_SERVICE, "ActiveConnections")).value)
            for ac_path in active_paths:
                try:
                    ac_intro = await bus.introspect(NM_SERVICE, ac_path)
                    ac_obj = bus.get_proxy_object(NM_SERVICE, ac_path, ac_intro)
                    ac_props = ac_obj.get_interface("org.freedesktop.DBus.Properties")
                    cid = str((await ac_props.call_get("org.freedesktop.NetworkManager.Connection.Active", "Id")).value)
                    if cid == ssid:
                        await nm_iface.call_deactivate_connection(ac_path)
                        break
                except Exception:
                    continue
            res = await self.list_wifi(False)
            res["ok"] = True
            return res
        except Exception as exc:
            return {"ok": False, "error": str(exc)}

    def _compute_throughput(self, iface: str) -> tuple[float, float]:
        counters = _read_iface_counters(iface)
        if counters is None:
            return 0.0, 0.0
        now = time.monotonic()
        rx, tx = counters
        prev = self._last_net_sample.get(iface)
        self._last_net_sample[iface] = (now, rx, tx)
        if prev is None:
            return 0.0, 0.0
        dt = max(0.05, now - prev[0])
        return max(0.0, (rx - prev[1]) / dt), max(0.0, (tx - prev[2]) / dt)

    async def get_details(self) -> dict[str, Any]:
        """Return rich NetworkManager connection details (SSID, signal, security, speed, freq/ch, BSSID, MAC, IPv4/IPv6, live RX/TX)."""
        empty: dict[str, Any] = {
            "connected": False,
            "kind": "none",
            "ssid": "",
            "interface": "",
            "connectionId": "",
            "signal": 0,
            "security": "",
            "bitrateMbps": 0,
            "frequencyMhz": 0,
            "frequencyGhz": "",
            "channel": 0,
            "bssid": "",
            "macAddress": "",
            "ipv4Address": "",
            "ipv4Prefix": 0,
            "ipv4Netmask": "",
            "ipv4Gateway": "",
            "ipv4Dns": [],
            "ipv6Address": "",
            "rxBps": 0.0,
            "txBps": 0.0,
            "hotspotActive": False,
        }
        root = await self._get_nm_root()
        if root is None:
            return empty
        bus, nm_obj = root
        try:
            nm_iface = nm_obj.get_interface(NM_SERVICE)
            dev_paths = await nm_iface.call_get_all_devices()
            chosen_wifi: tuple[str, dict[str, Any]] | None = None
            chosen_eth: tuple[str, dict[str, Any]] | None = None

            for dp in dev_paths:
                try:
                    d_intro = await bus.introspect(NM_SERVICE, dp)
                    d_obj = bus.get_proxy_object(NM_SERVICE, dp, d_intro)
                    d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                    dev_all = await d_props.call_get_all("org.freedesktop.NetworkManager.Device")
                    dtype = int(dev_all["DeviceType"].value)
                    state = int(dev_all["State"].value)
                    if dtype == NM_DEVICE_TYPE_WIFI and state == 100 and chosen_wifi is None:
                        chosen_wifi = (dp, dev_all)
                    elif dtype == NM_DEVICE_TYPE_ETHERNET and state == 100 and chosen_eth is None:
                        chosen_eth = (dp, dev_all)
                except Exception:
                    continue

            target = chosen_wifi or chosen_eth
            if target is None:
                return empty

            dp, dev_all = target
            is_wifi = chosen_wifi is not None
            iface = str(dev_all.get("Interface", type("V", (), {"value": ""})()).value)
            ac_path = str(dev_all.get("ActiveConnection", type("V", (), {"value": "/"})()).value)
            ip4_path = str(dev_all.get("Ip4Config", type("V", (), {"value": "/"})()).value)
            ip6_path = str(dev_all.get("Ip6Config", type("V", (), {"value": "/"})()).value)

            out = dict(empty)
            out["connected"] = True
            out["kind"] = "wifi" if is_wifi else "ethernet"
            out["interface"] = iface
            rx_bps, tx_bps = self._compute_throughput(iface)
            out["rxBps"] = round(rx_bps, 1)
            out["txBps"] = round(tx_bps, 1)

            # ActiveConnection ID & Hotspot check
            if ac_path and ac_path != "/":
                try:
                    ac_intro = await bus.introspect(NM_SERVICE, ac_path)
                    ac_obj = bus.get_proxy_object(NM_SERVICE, ac_path, ac_intro)
                    ac_props = ac_obj.get_interface("org.freedesktop.DBus.Properties")
                    out["connectionId"] = str((await ac_props.call_get("org.freedesktop.NetworkManager.Connection.Active", "Id")).value)
                    conn_path = str((await ac_props.call_get("org.freedesktop.NetworkManager.Connection.Active", "Connection")).value)
                    if conn_path and conn_path != "/":
                        c_intro = await bus.introspect(NM_SERVICE, conn_path)
                        c_obj = bus.get_proxy_object(NM_SERVICE, conn_path, c_intro)
                        c_iface = c_obj.get_interface("org.freedesktop.NetworkManager.Settings.Connection")
                        c_set = await c_iface.call_get_settings()
                        wsec = c_set.get("802-11-wireless", {})
                        mode_v = wsec.get("mode")
                        if mode_v is not None and str(mode_v.value) == "ap":
                            out["hotspotActive"] = True
                except Exception:
                    pass

            # Wireless-specific radio & AP details
            if is_wifi:
                try:
                    d_intro = await bus.introspect(NM_SERVICE, dp)
                    d_obj = bus.get_proxy_object(NM_SERVICE, dp, d_intro)
                    d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                    w_all = await d_props.call_get_all("org.freedesktop.NetworkManager.Device.Wireless")
                    out["macAddress"] = str(w_all.get("HwAddress", w_all.get("PermHwAddress", type("V", (), {"value": ""})())).value).upper()
                    bitrate_kbps = int(w_all.get("Bitrate", type("V", (), {"value": 0})()).value)
                    out["bitrateMbps"] = round(bitrate_kbps / 1000) if bitrate_kbps > 0 else 0
                    ap_path = str(w_all.get("ActiveAccessPoint", type("V", (), {"value": "/"})()).value)
                    if ap_path and ap_path != "/":
                        ap_intro = await bus.introspect(NM_SERVICE, ap_path)
                        ap_obj = bus.get_proxy_object(NM_SERVICE, ap_path, ap_intro)
                        ap_props = ap_obj.get_interface("org.freedesktop.DBus.Properties")
                        ap_all = await ap_props.call_get_all("org.freedesktop.NetworkManager.AccessPoint")
                        out["ssid"] = bytes(ap_all["Ssid"].value).decode("utf-8", errors="replace").strip()
                        out["signal"] = int(ap_all.get("Strength", type("V", (), {"value": 0})()).value)
                        out["bssid"] = str(ap_all.get("HwAddress", type("V", (), {"value": ""})()).value).upper()
                        freq = int(ap_all.get("Frequency", type("V", (), {"value": 0})()).value)
                        out["frequencyMhz"] = freq
                        out["frequencyGhz"] = f"{freq / 1000:.1f} GHz" if freq > 0 else ""
                        out["channel"] = _freq_to_channel(freq)
                        flags = int(ap_all.get("Flags", type("V", (), {"value": 0})()).value)
                        wpa_f = int(ap_all.get("WpaFlags", type("V", (), {"value": 0})()).value)
                        rsn_f = int(ap_all.get("RsnFlags", type("V", (), {"value": 0})()).value)
                        out["security"] = _parse_security_label(flags, wpa_f, rsn_f)
                except Exception:
                    pass
            else:
                try:
                    d_intro = await bus.introspect(NM_SERVICE, dp)
                    d_obj = bus.get_proxy_object(NM_SERVICE, dp, d_intro)
                    d_props = d_obj.get_interface("org.freedesktop.DBus.Properties")
                    e_all = await d_props.call_get_all("org.freedesktop.NetworkManager.Device.Wired")
                    out["macAddress"] = str(e_all.get("HwAddress", type("V", (), {"value": ""})()).value).upper()
                    out["bitrateMbps"] = int(e_all.get("Speed", type("V", (), {"value": 0})()).value)
                    out["ssid"] = out["connectionId"] or "Ethernet"
                except Exception:
                    pass

            # IPv4Config
            if ip4_path and ip4_path != "/":
                try:
                    i4_intro = await bus.introspect(NM_SERVICE, ip4_path)
                    i4_obj = bus.get_proxy_object(NM_SERVICE, ip4_path, i4_intro)
                    i4_props = i4_obj.get_interface("org.freedesktop.DBus.Properties")
                    i4_all = await i4_props.call_get_all("org.freedesktop.NetworkManager.IP4Config")
                    addrs = list(i4_all.get("AddressData", type("V", (), {"value": []})()).value)
                    if addrs and isinstance(addrs[0], dict):
                        out["ipv4Address"] = str(addrs[0].get("address", type("V", (), {"value": ""})()).value)
                        pref = int(addrs[0].get("prefix", type("V", (), {"value": 0})()).value)
                        out["ipv4Prefix"] = pref
                        out["ipv4Netmask"] = _prefix_to_netmask(pref)
                    out["ipv4Gateway"] = str(i4_all.get("Gateway", type("V", (), {"value": ""})()).value)
                    ns_data = list(i4_all.get("NameserverData", type("V", (), {"value": []})()).value)
                    out["ipv4Dns"] = [
                        str(ns.get("address", type("V", (), {"value": ""})()).value)
                        for ns in ns_data
                        if isinstance(ns, dict) and ns.get("address") is not None
                    ]
                except Exception:
                    pass

            # IPv6Config
            if ip6_path and ip6_path != "/":
                try:
                    i6_intro = await bus.introspect(NM_SERVICE, ip6_path)
                    i6_obj = bus.get_proxy_object(NM_SERVICE, ip6_path, i6_intro)
                    i6_props = i6_obj.get_interface("org.freedesktop.DBus.Properties")
                    i6_all = await i6_props.call_get_all("org.freedesktop.NetworkManager.IP6Config")
                    addrs6 = list(i6_all.get("AddressData", type("V", (), {"value": []})()).value)
                    for a6 in addrs6:
                        if isinstance(a6, dict) and a6.get("address") is not None:
                            ip6 = str(a6["address"].value)
                            if not ip6.startswith("fe80"):
                                out["ipv6Address"] = ip6
                                break
                    if not out["ipv6Address"] and addrs6 and isinstance(addrs6[0], dict) and addrs6[0].get("address"):
                        out["ipv6Address"] = str(addrs6[0]["address"].value)
                except Exception:
                    pass

            return out
        except Exception:
            return empty

    async def get_wifi_qr(self) -> dict[str, Any]:
        """Generate a scannable Wi-Fi QR matrix for the active Wi-Fi connection using NetworkManager D-Bus secrets."""
        details = await self.get_details()
        if not details.get("connected") or details.get("kind") != "wifi" or not details.get("ssid"):
            return {"ok": False, "error": "not_connected"}
        ssid = str(details["ssid"])
        sec = str(details.get("security") or "WPA2-PSK")
        auth_type = "nopass" if sec == "Open" else ("WEP" if sec == "WEP" else "WPA")
        psk = ""

        root = await self._get_nm_root()
        if root is not None and auth_type != "nopass":
            bus, nm_obj = root
            try:
                props = nm_obj.get_interface("org.freedesktop.DBus.Properties")
                active_paths = list((await props.call_get(NM_SERVICE, "ActiveConnections")).value)
                for ac_path in active_paths:
                    ac_intro = await bus.introspect(NM_SERVICE, ac_path)
                    ac_obj = bus.get_proxy_object(NM_SERVICE, ac_path, ac_intro)
                    ac_props = ac_obj.get_interface("org.freedesktop.DBus.Properties")
                    cid = str((await ac_props.call_get("org.freedesktop.NetworkManager.Connection.Active", "Id")).value)
                    if cid == details.get("connectionId") or cid == ssid:
                        conn_path = str((await ac_props.call_get("org.freedesktop.NetworkManager.Connection.Active", "Connection")).value)
                        c_intro = await bus.introspect(NM_SERVICE, conn_path)
                        c_obj = bus.get_proxy_object(NM_SERVICE, conn_path, c_intro)
                        c_iface = c_obj.get_interface("org.freedesktop.NetworkManager.Settings.Connection")
                        secrets = await c_iface.call_get_secrets("802-11-wireless-security")
                        wsec = secrets.get("802-11-wireless-security", {})
                        if "psk" in wsec:
                            psk = str(wsec["psk"].value)
                        elif "wep-key0" in wsec:
                            psk = str(wsec["wep-key0"].value)
                        break
            except Exception:
                pass

        payload = f"WIFI:T:{auth_type};S:{escape_wifi_qr(ssid)};P:{escape_wifi_qr(psk)};;"
        matrix = encode_qr_matrix(payload)
        return {
            "ok": True,
            "ssid": ssid,
            "security": sec,
            "hasPassword": bool(psk) or auth_type == "nopass",
            "size": len(matrix),
            "matrix": ["".join("1" if cell else "0" for cell in row) for row in matrix],
        }

    async def toggle_hotspot(self) -> dict[str, Any]:
        """Start or stop a Wi-Fi Hotspot safely without shell=True."""
        details = await self.get_details()
        if details.get("hotspotActive") and details.get("connectionId"):
            return await self.disconnect_wifi(str(details["connectionId"]))
        if not shutil.which("nmcli"):
            return {"ok": False, "error": "nmcli_unavailable"}
        rc, out, err = await run_cmd_async(["nmcli", "device", "wifi", "hotspot"], timeout=8.0)
        if rc != 0:
            return {"ok": False, "error": (err or out).strip() or "hotspot_failed"}
        return {"ok": True, "details": await self.get_details()}

    async def _iwd_summary(self) -> dict[str, Any]:
        """Optional fallback for minimal Arch/Wayland systems running net.connman.iwd without NetworkManager."""
        bus = await self.dbus.system()
        if bus is None:
            return {"wifiAvailable": False, "wifiEnabled": False, "wifiSsid": "", "wiredConnected": False}
        try:
            intro = await bus.introspect("net.connman.iwd", "/")
            obj = bus.get_proxy_object("net.connman.iwd", "/", intro)
            om = obj.get_interface("org.freedesktop.DBus.ObjectManager")
            managed = await om.call_get_managed_objects()
            wifi_available = False
            powered = False
            ssid = ""
            for _path, ifaces in managed.items():
                if "net.connman.iwd.Device" in ifaces:
                    wifi_available = True
                    powered = bool(ifaces["net.connman.iwd.Device"].get("Powered", type("V", (), {"value": False})()).value)
                if "net.connman.iwd.Network" in ifaces:
                    net = ifaces["net.connman.iwd.Network"]
                    if bool(net.get("Connected", type("V", (), {"value": False})()).value):
                        ssid = str(net.get("Name", type("V", (), {"value": ""})()).value)
            return {
                "wifiAvailable": wifi_available,
                "wifiEnabled": powered,
                "wifiSsid": ssid,
                "wiredConnected": False,
            }
        except Exception:
            return {"wifiAvailable": False, "wifiEnabled": False, "wifiSsid": "", "wiredConnected": False}
