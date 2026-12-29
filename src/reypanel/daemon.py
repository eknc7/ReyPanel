# SPDX-License-Identifier: MIT
"""Main long-lived async JSON-RPC backend daemon for ReyPanel."""

from __future__ import annotations

import argparse
import asyncio
import ctypes
import gc
import json
import os
import signal
import sys
from pathlib import Path
from typing import Any

_LIBC: Any = None


def _trim_python_heap() -> None:
    """Reclaim freed Python & glibc heap pages back to the Linux kernel."""
    global _LIBC
    gc.collect()
    try:
        if _LIBC is None:
            _LIBC = ctypes.CDLL("libc.so.6")
        _LIBC.malloc_trim(0)
    except Exception:
        pass

from reypanel import __version__
from reypanel.adapters import ScreenshotPortal, create_adapter
from reypanel.backends.activities import LiveActivityBackend
from reypanel.backends.audio import AudioBackend
from reypanel.backends.bluetooth import BluetoothAndBatteryBackend
from reypanel.backends.brightness import BrightnessBackend
from reypanel.backends.clipboard import ClipboardBackend
from reypanel.backends.converter import FileConverterBackend
from reypanel.backends.dbus_conn import DBusPool
from reypanel.backends.hardware_events import HardwarePopupsBackend, read_sysfs_power_snapshot
from reypanel.backends.lanbeam import LanBeamBackend
from reypanel.backends.lyrics import LyricsBackend
from reypanel.backends.mpris import MprisBackend
from reypanel.backends.network import NetworkBackend
from reypanel.backends.notifications import NotificationsBackend
from reypanel.backends.power import PowerProfilesBackend
from reypanel.backends.preview import QuickPreviewBackend
from reypanel.backends.privacy import PrivacyAndCallBackend
from reypanel.backends.screentime import ScreenTimeBackend
from reypanel.backends.search import SearchBackend
from reypanel.backends.storage import StorageBackend, parse_natural_reminder
from reypanel.backends.telemetry import TelemetryBackend
from reypanel.backends.tools_extra import ExtraToolsBackend, decode_devly_snippet
from reypanel.backends.weather import WeatherBackend
from reypanel.backends.window_state import WindowStateBackend
from reypanel.core.cmd import detect_preferred_binary, open_path_or_url, spawn_detached
from reypanel.core.config import ConfigManager
from reypanel.core.demo import DemoBackend
from reypanel.core.router import default_capabilities_for, detect_compositor
from reypanel.core.xdg import get_user_dirs, get_xdg_paths


class ReyPanelDaemon:
    """Single event-driven backend service speaking NDJSON JSON-RPC over stdin/stdout."""

    def __init__(self, demo_mode: bool = False) -> None:
        self.demo_mode = demo_mode or os.environ.get("REYPANEL_DEMO") == "1"
        self.paths = get_xdg_paths()
        self.config = ConfigManager(self.paths)
        self.compositor = "demo" if self.demo_mode else detect_compositor()
        self.demo = DemoBackend() if self.demo_mode else None

        self.dbus = DBusPool()
        self.storage = StorageBackend(self.paths)
        self.adapter = create_adapter(self.compositor, self.config)
        self.portal = ScreenshotPortal(self.config)
        self.brightness = BrightnessBackend(self.dbus, self.config, self.compositor)
        self.power = PowerProfilesBackend(self.dbus)
        self.network = NetworkBackend(self.dbus)
        self.bt = BluetoothAndBatteryBackend(self.dbus)
        self.audio = AudioBackend()
        self.mpris = MprisBackend(self.dbus)
        self.notifications = NotificationsBackend(self.dbus, self.config, on_update=self._on_notif_update)
        self.telemetry = TelemetryBackend()
        self.clipboard = ClipboardBackend(self.dbus, self.config, self.storage, self.compositor)
        self.weather = WeatherBackend(self.config, self.storage, self.paths)
        self.lyrics = LyricsBackend(self.config, self.paths)
        self.search = SearchBackend(self.storage)
        self.screentime = ScreenTimeBackend(self.paths, self.compositor)
        self.converter = FileConverterBackend()
        self.window_state = WindowStateBackend(self.compositor)
        self.preview = QuickPreviewBackend()
        self.privacy = PrivacyAndCallBackend()
        self.hw_popups = HardwarePopupsBackend()
        self.activities = LiveActivityBackend()
        self.extra_tools = ExtraToolsBackend(self.dbus, self.paths.runtime_dir)
        self.lan_beam = LanBeamBackend(on_file_received=self._on_beam_received)

        self._monitors_cache: list[dict[str, Any]] = []
        self._active_monitor_id: str = ""
        self._caffeine_proc: Any = None
        self._airplane_mode: bool = False
        self._dnd_mode: bool = False
        self._st_task: asyncio.Task[None] | None = None
        self._ws_task: asyncio.Task[None] | None = None
        self._trim_task: asyncio.Task[None] | None = None
        self._island_task: asyncio.Task[None] | None = None
        self._last_ws: dict[str, Any] = {"maximized": False, "fullscreen": False}

    def emit_event(self, event_name: str, data: dict[str, Any]) -> None:
        line = json.dumps({"event": event_name, "data": data}, ensure_ascii=False)
        sys.stdout.write(line + "\n")
        sys.stdout.flush()

    def _on_notif_update(self) -> None:
        self.emit_event("notifications", self.notifications.get_state())

    def _on_beam_received(self, path: Path) -> None:
        res = self.storage.add_shelf_file(str(path))
        self.emit_event("beam_received", {"name": path.name, "path": str(path), "shelf": res.get("shelf", [])})

    async def startup(self) -> None:
        if not self.demo_mode:
            await self.notifications.initialize()
            self.clipboard.start_watcher()

            async def _push_audio() -> None:
                bt_state = await self.bt.get_bluetooth_state()
                info = await self.audio.get_info(bt_state.get("peripherals"))
                self.emit_event("audio", info)

            async def _push_volume(quick: dict[str, Any]) -> None:
                self.emit_event("audio_volume", quick)

            self.audio.start_event_watcher(_push_audio, on_volume_change=_push_volume)

            async def _track_screentime() -> None:
                try:
                    while True:
                        await asyncio.sleep(30)
                        app_name = await self.screentime.detect_active_app()
                        if app_name:
                            self.screentime.record_seconds(app_name, 30)
                except asyncio.CancelledError:
                    pass

            self._st_task = asyncio.create_task(_track_screentime())

            if self.compositor == "kde":
                def _on_kwin_ws(st: dict[str, Any]) -> None:
                    self._last_ws = st
                    self.emit_event("window_state", st)

                await self.window_state.start_kwin_watcher(self.dbus, self.paths.runtime_dir, _on_kwin_ws)
            elif self.window_state.supported:
                async def _watch_window_state() -> None:
                    try:
                        while True:
                            await asyncio.sleep(1.5)
                            st = await self.window_state.detect()
                            if (
                                st.get("maximized") != self._last_ws.get("maximized")
                                or st.get("fullscreen") != self._last_ws.get("fullscreen")
                            ):
                                self._last_ws = st
                                self.emit_event("window_state", st)
                    except asyncio.CancelledError:
                        pass

                self._ws_task = asyncio.create_task(_watch_window_state())

            async def _periodic_trim() -> None:
                try:
                    await asyncio.sleep(5)
                    _trim_python_heap()
                    while True:
                        await asyncio.sleep(90)
                        _trim_python_heap()
                except asyncio.CancelledError:
                    pass

            self._trim_task = asyncio.create_task(_periodic_trim())

            # Export org.reypanel.LiveActivity D-Bus interface for external script live activities
            try:
                sess_bus = await self.dbus.session()
                await self.activities.export_dbus_service(
                    sess_bus,
                    lambda: self.emit_event("activities", {"items": self.activities.get_snapshot()}),
                )
            except Exception:
                pass

            # Opt-in LAN Beam auto-start if configured
            if bool(self.config.get("lan_beam", "enabled", False)):
                try:
                    await self.lan_beam.start()
                except Exception:
                    pass

            # Unified lightweight 2.5s monitor: Mic/Cam privacy, USB-C/BT popups, and long builds/agents
            async def _island_monitor() -> None:
                tick = 0
                try:
                    while True:
                        await asyncio.sleep(2.5)
                        tick += 1
                        if bool(self.config.get("general", "privacy_monitor_enabled", True)):
                            self.privacy.set_ignored_camera_pid(self.extra_tools.mirror_pid())
                            pstate, pchanged = await self.privacy.poll()
                            if pchanged:
                                self.emit_event("privacy", pstate)

                        if bool(self.config.get("general", "build_monitor_enabled", True)) and (tick % 2 == 0):
                            items, finished, achanged = self.activities.poll()
                            if achanged:
                                self.emit_event("activities", {"items": items})
                            for fb in finished:
                                self.emit_event("build_finished", fb)

                        if bool(self.config.get("general", "hw_popups_enabled", True)):
                            psnap = read_sysfs_power_snapshot()
                            bt_devs = []
                            codec_lbl = ""
                            audio_mac = ""
                            if tick % 2 == 1:
                                bt_st = await self.bt.get_bluetooth_state()
                                bt_devs = bt_st.get("devices") or []
                                if any(d.get("connected") and d.get("isAudio") for d in bt_devs):
                                    ainfo = await self.audio.get_info(bt_st.get("peripherals"))
                                    if ainfo.get("isBluetooth"):
                                        codec_lbl = str(ainfo.get("activeCodec") or "")
                                        audio_mac = str(ainfo.get("cardName") or ainfo.get("sinkName") or "")
                            else:
                                bt_devs = list(self.hw_popups._prev_bt_connected.values())
                            for pop in self.hw_popups.check_transitions(psnap, bt_devs, codec_lbl, audio_mac):
                                self.emit_event("hw_popup", pop)
                except asyncio.CancelledError:
                    pass

            self._island_task = asyncio.create_task(_island_monitor())

        self.emit_event(
            "ready",
            {
                "version": __version__,
                "demo": self.demo_mode,
                "compositor": self.compositor,
                "config": self.config.config,
                "colors": self.config.colors,
                "readOnlyConfig": self.config.read_only,
            },
        )

    def shutdown(self) -> None:
        if self._st_task and not self._st_task.done():
            self._st_task.cancel()
        if self._ws_task and not self._ws_task.done():
            self._ws_task.cancel()
        if self._trim_task and not self._trim_task.done():
            self._trim_task.cancel()
        if self._island_task and not self._island_task.done():
            self._island_task.cancel()
        self.extra_tools.stop_mirror()
        if self._caffeine_proc is not None and self._caffeine_proc.poll() is None:
            try:
                self._caffeine_proc.terminate()
            except OSError:
                pass
        self.audio.stop()
        self.clipboard.stop()
        self.dbus.close()

    async def _build_display_status(self) -> dict[str, Any]:
        if self.demo is not None:
            return self.demo.get_display_status()

        comp_mons = await self.adapter.get_monitors()
        bri_mons = await self.brightness.list_displays()
        ddc_avail = self.brightness.has_ddc_access()

        monitors: list[dict[str, Any]] = []
        if comp_mons:
            for idx, cm in enumerate(comp_mons):
                entry = cm.to_dict()
                entry["ddcAvailable"] = ddc_avail
                if idx < len(bri_mons):
                    entry["brightness"] = bri_mons[idx]["brightness"]
                    entry["displayId"] = bri_mons[idx]["id"]
                    if bri_mons[idx].get("label") and entry["label"] == entry["output"]:
                        entry["label"] = bri_mons[idx]["label"]
                else:
                    entry["displayId"] = entry["id"]
                monitors.append(entry)
        elif bri_mons:
            for bm in bri_mons:
                monitors.append(
                    {
                        "id": bm["id"],
                        "displayId": bm["id"],
                        "output": bm["output"],
                        "label": bm["label"],
                        "brightness": bm["brightness"],
                        "hdrCapable": False,
                        "hdr": False,
                        "sdrNits": 250,
                        "ddcAvailable": ddc_avail,
                        "backend": bm["backend"],
                    }
                )
        else:
            monitors.append(
                {
                    "id": "primary",
                    "displayId": "primary",
                    "output": "primary",
                    "label": "Display",
                    "brightness": 100,
                    "hdrCapable": False,
                    "hdr": False,
                    "sdrNits": 250,
                    "ddcAvailable": ddc_avail,
                    "backend": "none",
                }
            )

        self._monitors_cache = monitors
        active = next((m for m in monitors if m["id"] == self._active_monitor_id), monitors[0])
        self._active_monitor_id = active["id"]

        nl_supported, nl_active = await self.adapter.get_night_light()
        pwr = await self.power.get_status()
        net = await self.network.get_summary()
        bt = await self.bt.get_bluetooth_state()

        return {
            "monitors": monitors,
            "activeMonitorId": active["id"],
            "displayId": active.get("displayId", active["id"]),
            "label": active["label"],
            "output": active["output"],
            "brightness": active["brightness"],
            "hdrCapable": bool(active["hdrCapable"]),
            "hdr": bool(active["hdr"]),
            "sdrNits": int(active["sdrNits"]),
            "ddcAvailable": bool(active["ddcAvailable"]),
            "supportsNightLight": nl_supported,
            "nightLight": nl_active,
            "supportsPowerProfiles": bool(pwr["available"]),
            "powerProfile": pwr["activeProfile"],
            "wifiAvailable": bool(net["wifiAvailable"]),
            "wifiEnabled": bool(net["wifiEnabled"]),
            "wifiSsid": net["wifiSsid"],
            "wiredConnected": bool(net["wiredConnected"]),
            "btAvailable": bool(bt["available"]),
            "btPowered": bool(bt["powered"]),
            "btDevices": bt["peripherals"],
            "systemBattery": bt["systemBattery"],
            "batteryDetails": bt["batteryDetails"],
            "micMuted": await self.audio.get_mic_muted(),
            "caffeine": self._caffeine_proc is not None and self._caffeine_proc.poll() is None,
            "airplane": self._airplane_mode,
            "dnd": self._dnd_mode,
        }

    def _open_system_tool(self, action: str) -> dict[str, Any]:
        tools_cfg = self.config.config.get("tools", {})
        user_dirs = get_user_dirs()

        if action == "lock_session":
            return {"ok": spawn_detached(["loginctl", "lock-session"])}
        if action == "files":
            cfg = str(tools_cfg.get("file_manager", ""))
            argv = detect_preferred_binary(cfg, ["xdg-open"])
            if argv == ["xdg-open"]:
                return {"ok": open_path_or_url(str(Path.home()))}
            return {"ok": spawn_detached(argv)}
        if action == "pictures":
            return {"ok": open_path_or_url(str(user_dirs["PICTURES"]))}
        if action == "terminal":
            term_env = os.environ.get("TERMINAL", "")
            cfg = str(tools_cfg.get("terminal", "")) or term_env
            argv = detect_preferred_binary(
                cfg,
                ["kitty", "foot", "alacritty", "wezterm", "ghostty", "gnome-terminal", "xfce4-terminal", "xterm"],
            )
            return {"ok": spawn_detached(argv)}
        if action == "system_monitor":
            cfg = str(tools_cfg.get("system_monitor", ""))
            argv = detect_preferred_binary(cfg, ["missioncenter", "resources", "gnome-system-monitor", "btop", "htop"])
            return {"ok": spawn_detached(argv)}
        if action == "display_settings":
            cfg = str(tools_cfg.get("display_settings", ""))
            candidates = ["kcmshell6 kcm_kscreen", "nwg-displays", "wdisplays", "gnome-control-center display", "cosmic-settings"]
            argv = detect_preferred_binary(cfg, candidates)
            return {"ok": spawn_detached(argv)}
        if action == "network_settings":
            candidates = ["kcmshell6 kcm_networkmanagement", "nm-connection-editor", "gnome-control-center wifi", "cosmic-settings"]
            return {"ok": spawn_detached(detect_preferred_binary("", candidates))}
        if action == "bluetooth_settings":
            candidates = ["kcmshell6 kcm_bluetooth", "blueman-manager", "gnome-control-center bluetooth", "cosmic-settings"]
            return {"ok": spawn_detached(detect_preferred_binary("", candidates))}
        if action == "audio_settings":
            candidates = ["kcmshell6 kcm_pulseaudio", "pavucontrol", "gnome-control-center sound", "cosmic-settings"]
            return {"ok": spawn_detached(detect_preferred_binary("", candidates))}
        if action == "power_settings":
            candidates = ["kcmshell6 kcm_powerdevilprofilesconfig", "gnome-control-center power", "cosmic-settings"]
            return {"ok": spawn_detached(detect_preferred_binary("", candidates))}
        return {"ok": False, "error": f"unknown_tool:{action}"}

    async def handle_call(self, method: str, params: dict[str, Any]) -> dict[str, Any]:
        if method == "config.get":
            return {"config": self.config.config, "colors": self.config.colors, "readOnlyConfig": self.config.read_only}
        if method == "config.reload":
            self.config.reload()
            payload = {"config": self.config.config, "colors": self.config.colors, "readOnlyConfig": self.config.read_only}
            self.emit_event("config", payload)
            return payload
        if method == "config.enable_online":
            key = str(params.get("key") or "")
            if key in self.config.config.get("online", {}):
                self.config.set_value("online", key, True, persist=True)
                self.emit_event("config", {"config": self.config.config, "colors": self.config.colors, "readOnlyConfig": self.config.read_only})
                return {"ok": True, "key": key, "value": True}
            return {"ok": False}
        if method == "config.set_setting":
            sec = str(params.get("section") or "")
            key = str(params.get("key") or "")
            val = params.get("value")
            if sec in ("general", "appearance", "online", "notifications", "clipboard") and key:
                saved = self.config.set_value(sec, key, val, persist=True)
                self.emit_event("config", {"config": self.config.config, "colors": self.config.colors, "readOnlyConfig": self.config.read_only})
                return {"ok": True, "saved": saved, "readOnlyConfig": self.config.read_only}
            return {"ok": False}
        if method == "config.set_accent":
            acc = str(params.get("accent") or "")
            ok = self.config.set_accent(acc, persist=True)
            self.emit_event("config", {"config": self.config.config, "colors": self.config.colors, "readOnlyConfig": self.config.read_only})
            return {"ok": ok, "colors": self.config.colors, "readOnlyConfig": self.config.read_only}

        # Display & Controls
        if method == "display.status":
            return await self._build_display_status()
        if method == "display.select_monitor":
            mid = str(params.get("id") or "")
            if self.demo:
                return self.demo.select_monitor(mid)
            self._active_monitor_id = mid
            return await self._build_display_status()
        if method == "display.set_brightness":
            pct = int(round(float(params.get("percent", 50))))
            did = str(params.get("displayId") or self._active_monitor_id)
            if self.demo:
                return self.demo.set_brightness(pct, did)
            return await self.brightness.set_brightness(did, pct)
        if method == "display.toggle_hdr":
            en = bool(params.get("enabled", False))
            out = str(params.get("output") or "")
            if self.demo:
                return self.demo.toggle_hdr(en, out)
            return await self.adapter.set_hdr(out, en)
        if method == "display.set_sdr_nits":
            nits = int(params.get("nits", 250))
            out = str(params.get("output") or "")
            if self.demo:
                return self.demo.set_sdr_nits(nits, out)
            return await self.adapter.set_sdr_nits(out, nits)
        if method == "display.toggle_nightlight":
            if self.demo:
                return self.demo.toggle_night_light()
            return await self.adapter.toggle_night_light()

        # Power
        if method == "power.cycle":
            if self.demo:
                return self.demo.cycle_power_profile()
            return await self.power.cycle_profile()
        if method == "power.set":
            prof = str(params.get("profile") or "balanced")
            if self.demo:
                self.demo._power_profile = prof
                return {"ok": True, "available": True, "powerProfile": prof}
            return await self.power.set_profile(prof)

        # Network (Wi-Fi via NetworkManager D-Bus — never CLI password args)
        if method == "wifi.toggle":
            en = bool(params.get("enabled", True))
            if self.demo:
                self.demo._wifi_enabled = en
                return {"ok": True, "wifiEnabled": en}
            return await self.network.set_wifi_enabled(en)
        if method == "wifi.list":
            if self.demo:
                return self.demo.get_wifi_list()
            return await self.network.list_wifi(rescan=bool(params.get("rescan", False)))
        if method == "wifi.details":
            if self.demo:
                return self.demo.get_wifi_details()
            return await self.network.get_details()
        if method == "wifi.qr":
            if self.demo:
                return self.demo.get_wifi_qr()
            return await self.network.get_wifi_qr()
        if method == "wifi.hotspot":
            if self.demo:
                return {"ok": True, "details": self.demo.get_wifi_details()}
            return await self.network.toggle_hotspot()
        if method == "wifi.connect":
            ssid = str(params.get("ssid") or "")
            password = str(params.get("password") or "")
            if self.demo:
                self.demo._wifi_ssid = ssid
                return self.demo.get_wifi_list()
            return await self.network.connect_wifi(ssid, password)
        if method == "wifi.disconnect":
            ssid = str(params.get("ssid") or "")
            if self.demo:
                self.demo._wifi_ssid = ""
                return self.demo.get_wifi_list()
            return await self.network.disconnect_wifi(ssid)

        # Bluetooth
        if method == "bt.toggle":
            en = bool(params.get("powered", True))
            if self.demo:
                self.demo._bt_powered = en
                return {"ok": True, "powered": en}
            return await self.bt.set_powered(en)
        if method == "bt.list":
            if self.demo:
                return self.demo.get_bt_list()
            return await self.bt.get_bluetooth_state()
        if method == "bt.toggle_device":
            mac = str(params.get("mac") or "")
            conn = bool(params.get("connect", True))
            if self.demo:
                for d in self.demo._bt_devices:
                    if d["mac"] == mac:
                        d["connected"] = conn
                return self.demo.get_bt_list()
            return await self.bt.toggle_device(mac, conn)
        if method == "bt.scan":
            if self.demo:
                return self.demo.get_bt_list()
            return await self.bt.scan()

        # Audio
        if method == "audio.info":
            if self.demo:
                return self.demo.get_audio_info()
            bt_st = await self.bt.get_bluetooth_state()
            return await self.audio.get_info(bt_st.get("peripherals"))
        if method == "audio.set_volume":
            pct = int(round(float(params.get("percent", 50))))
            if self.demo:
                return self.demo.set_volume(pct)
            return await self.audio.set_volume(pct)
        if method == "audio.toggle_mute":
            if self.demo:
                return self.demo.toggle_mute()
            return await self.audio.toggle_mute()
        if method == "audio.toggle_mic":
            if self.demo:
                self.demo._mic_muted = not self.demo._mic_muted
                return {"ok": True, "micMuted": self.demo._mic_muted}
            return await self.audio.toggle_mic_mute()
        if method == "system.toggle_caffeine":
            if self.demo:
                self.demo._caffeine = not self.demo._caffeine
                return {"ok": True, "caffeine": self.demo._caffeine}
            import shutil, subprocess

            if self._caffeine_proc is not None and self._caffeine_proc.poll() is None:
                self._caffeine_proc.terminate()
                self._caffeine_proc = None
                return {"ok": True, "caffeine": False}
            if shutil.which("systemd-inhibit"):
                self._caffeine_proc = subprocess.Popen(
                    ["systemd-inhibit", "--what=idle:sleep", "--who=ReyPanel", "--why=Keep Awake", "sleep", "infinity"],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    shell=False,
                )
                return {"ok": True, "caffeine": True}
            return {"ok": False, "caffeine": False}
        if method == "system.toggle_airplane":
            if self.demo:
                self.demo._airplane = not self.demo._airplane
                if self.demo._airplane:
                    self.demo._wifi_enabled = False
                    self.demo._bt_powered = False
                return {"ok": True, "airplane": self.demo._airplane}
            self._airplane_mode = not self._airplane_mode
            if self._airplane_mode:
                await self.network.set_wifi_enabled(False)
                await self.bt.set_powered(False)
            else:
                await self.network.set_wifi_enabled(True)
            return {"ok": True, "airplane": self._airplane_mode}
        if method == "system.toggle_dnd":
            if self.demo:
                self.demo._dnd = not self.demo._dnd
                return {"ok": True, "dnd": self.demo._dnd}
            self._dnd_mode = not self._dnd_mode
            return {"ok": True, "dnd": self._dnd_mode}
        if method == "audio.cycle_sink":
            if self.demo:
                return self.demo.get_audio_info()
            return await self.audio.cycle_sink()
        if method == "audio.set_codec":
            card = str(params.get("cardName") or "")
            prof = str(params.get("profileId") or "")
            ckey = str(params.get("codecKey") or "")
            if self.demo:
                return self.demo.set_codec(prof)
            return await self.audio.set_bt_codec(card, prof, ckey)
        if method == "audio.set_ldac_quality":
            qual = str(params.get("quality") or "auto")
            card = str(params.get("cardName") or "")
            if self.demo:
                return self.demo.set_ldac_quality(qual)
            return await self.audio.set_ldac_quality(qual, card)
        if method == "audio.set_rate":
            rate = int(params.get("rateHz", 0))
            if self.demo:
                return self.demo.set_rate(rate)
            return await self.audio.set_sample_rate(rate)
        if method == "audio.mixer":
            if self.demo:
                return self.demo.get_audio_mixer()
            return await self.audio.get_mixer()
        if method == "audio.set_default_sink":
            name = str(params.get("name") or "")
            if self.demo:
                return {"ok": True, "mixer": self.demo.get_audio_mixer(), "info": self.demo.get_audio_info()}
            return await self.audio.set_default_sink(name)
        if method == "audio.set_default_source":
            name = str(params.get("name") or "")
            if self.demo:
                return {"ok": True, "mixer": self.demo.get_audio_mixer()}
            return await self.audio.set_default_source(name)
        if method == "audio.set_source_volume":
            pct = int(round(float(params.get("percent", 50))))
            if self.demo:
                return {"ok": True, "volume": pct}
            return await self.audio.set_source_volume(pct)
        if method == "audio.set_stream_volume":
            sid = int(params.get("streamId", 0))
            pct = int(round(float(params.get("percent", 100))))
            if self.demo:
                return {"ok": True, "streamId": sid, "volume": pct}
            return await self.audio.set_stream_volume(sid, pct)
        if method == "audio.toggle_stream_mute":
            sid = int(params.get("streamId", 0))
            if self.demo:
                return {"ok": True, "mixer": self.demo.get_audio_mixer()}
            return await self.audio.toggle_stream_mute(sid)

        # Media & Lyrics
        if method == "media.state":
            if self.demo:
                return self.demo.get_media_state()
            st = await self.mpris.get_state()
            if st.get("hasPlayer") and st.get("title"):
                self.storage.save_last_played(st["title"], st.get("artist", ""), st.get("artUrl", ""), st.get("identity", ""))
            return st
        if method == "media.select_player":
            pid = str(params.get("playerId") or "")
            if not self.demo:
                self.mpris.select_player(pid)
            return await self.handle_call("media.state", {})
        if method == "media.control":
            act = str(params.get("action") or "")
            val = params.get("value")
            if self.demo:
                if act == "play_pause":
                    self.demo._playing = not self.demo._playing
                elif act == "seek_us" and val is not None:
                    self.demo._position_us = max(0, min(self.demo._length_us, int(val)))
                return self.demo.get_media_state()
            await self.mpris.control(act, val)
            return await self.mpris.get_state()
        if method == "lyrics.get":
            if self.demo:
                return self.demo.get_demo_lyrics()
            return await self.lyrics.get_lyrics(
                str(params.get("title") or ""),
                str(params.get("artist") or ""),
                str(params.get("album") or ""),
                int(params.get("durationSec") or 0),
            )
        if method == "lyrics.translate":
            tgt = str(params.get("targetLang") or "auto")
            if self.demo:
                return self.demo.translate_demo_lyrics(tgt)
            return await self.lyrics.translate_lyrics(
                str(params.get("title") or ""),
                str(params.get("artist") or ""),
                tgt,
            )
        if method == "translate.text":
            txt = str(params.get("text") or "")
            tgt = str(params.get("targetLang") or "auto")
            if self.demo:
                return self.demo.translate_demo_text(txt, tgt)
            return await self.lyrics.translate_text(txt, tgt)
        if method == "lyrics.set_offset":
            off = int(params.get("offsetMs") or 0)
            if self.demo:
                self.demo._lyrics_offset_ms = off
                return {"ok": True, "offsetMs": off}
            return self.lyrics.set_offset(str(params.get("title") or ""), str(params.get("artist") or ""), off)
        if method == "lyrics.track_duration":
            if self.demo:
                return {"title": str(params.get("title") or ""), "durationUs": self.demo._length_us}
            return await self.lyrics.lookup_track_duration(str(params.get("title") or ""), str(params.get("artist") or ""))

        # Telemetry & Processes
        if method == "telemetry.get":
            if self.demo:
                return self.demo.get_telemetry()
            return await self.telemetry.collect(include_gpu=bool(params.get("includeGpu", True)))
        if method == "proc.kill":
            if self.demo:
                return {"ok": True}
            try:
                os.kill(int(params.get("pid", 0)), signal.SIGTERM)
                return {"ok": True}
            except OSError as exc:
                return {"ok": False, "error": str(exc)}

        # Drives, Weather, Search, Storage
        if method == "drives.list":
            if self.demo:
                return self.demo.get_drives()
            return self.storage.get_drives()
        if method == "weather.get":
            if self.demo:
                return self.demo.get_weather()
            return await self.weather.get_weather(force=bool(params.get("force", False)))
        if method == "weather.search_cities":
            if self.demo:
                return {"cities": [{"name": "Zurich", "subtitle": "CH", "lat": 47.37, "lon": 8.54}]}
            return await self.weather.search_cities(str(params.get("query") or ""), str(params.get("lang") or "en"))
        if method == "weather.select_city":
            if self.demo:
                return self.demo.get_weather()
            self.storage.save_weather_prefs(str(params.get("name") or ""), float(params.get("lat") or 0), float(params.get("lon") or 0), "manual")
            return await self.weather.get_weather(force=True)
        if method == "weather.auto_location":
            if self.demo:
                return self.demo.get_weather()
            self.config.set_value("online", "auto_ip_location", True, persist=True)
            self.storage.save_weather_prefs("", 0.0, 0.0, "auto")
            return await self.weather.get_weather(force=True)
        if method == "weather.remove_city":
            if self.demo:
                return {"ok": True, "savedCities": []}
            return {"ok": True, "savedCities": self.storage.remove_saved_city(str(params.get("name") or ""))}

        if method == "search.query":
            if self.demo:
                return self.demo.search_items(str(params.get("query") or ""))
            return self.search.search(str(params.get("query") or ""))
        if method == "search.launch":
            if self.demo:
                return {"ok": True}
            return self.search.launch(
                str(params.get("type") or "app"),
                str(params.get("target") or ""),
                str(params.get("name") or ""),
                str(params.get("icon") or ""),
            )

        if method == "clipboard.list":
            if self.demo:
                return self.demo.get_clipboard()
            return await self.clipboard.get_items()
        if method == "clipboard.copy":
            if self.demo:
                return {"ok": True}
            return await self.clipboard.copy_text(str(params.get("text") or ""))
        if method == "clipboard.clear":
            if self.demo:
                self.demo._clipboard = []
                return {"ok": True}
            return await self.clipboard.clear()
        if method == "clipboard.pin":
            if self.demo:
                return {"ok": True}
            return self.storage.toggle_pin_clipboard(str(params.get("text") or ""))
        if method == "clipboard.toggle_pause":
            if self.demo:
                self.demo._clipboard_paused = not self.demo._clipboard_paused
                return {"ok": True, "paused": self.demo._clipboard_paused}
            return self.clipboard.toggle_paused()
        if method == "clipboard.delete":
            txt = str(params.get("text") or "")
            if self.demo:
                self.demo._clipboard = [c for c in self.demo._clipboard if c["text"] != txt]
                return {"ok": True}
            return self.clipboard.delete_entry(txt)

        if method == "notifications.list":
            if self.demo:
                return self.demo.get_notifications()
            return self.notifications.get_state()
        if method == "notifications.dismiss":
            nid = int(params.get("id", 0))
            if self.demo:
                self.demo._notifications = [n for n in self.demo._notifications if n["id"] != nid]
                return self.demo.get_notifications()
            return self.notifications.dismiss(nid)
        if method == "notifications.clear":
            if self.demo:
                self.demo._notifications = []
                return self.demo.get_notifications()
            return self.notifications.clear_all()

        if method == "state.get":
            if self.demo:
                return self.demo.get_state()
            return self.storage.get_user_state()
        if method == "state.save_note":
            if self.demo:
                return {"ok": True, "notes": self.demo._notes}
            return self.storage.save_note(str(params.get("id") or ""), str(params.get("title") or ""), str(params.get("body") or ""))
        if method == "state.delete_note":
            if self.demo:
                return {"ok": True, "notes": self.demo._notes}
            return self.storage.delete_note(str(params.get("id") or ""))
        if method == "state.add_reminder":
            raw_text = str(params.get("text") or "")
            date_str = str(params.get("date") or "")
            time_str = str(params.get("time") or "")
            if self.demo:
                self.demo._reminders.append(
                    {"id": f"rem_{len(self.demo._reminders)+1}", "date": date_str, "time": time_str, "text": raw_text, "fired": False}
                )
                return {"ok": True, "reminders": self.demo._reminders}
            return self.storage.add_reminder(date_str, time_str, raw_text)
        if method == "state.parse_reminder":
            return parse_natural_reminder(str(params.get("raw") or ""))
        if method == "state.mark_reminder_fired":
            rid = str(params.get("id") or "")
            if self.demo:
                for r in self.demo._reminders:
                    if r.get("id") == rid:
                        r["fired"] = True
                return {"ok": True, "reminders": self.demo._reminders}
            return self.storage.mark_reminder_fired(rid)
        if method == "state.delete_reminder":
            rid = str(params.get("id") or "")
            if self.demo:
                self.demo._reminders = [r for r in self.demo._reminders if r.get("id") != rid]
                return {"ok": True, "reminders": self.demo._reminders}
            return self.storage.delete_reminder(rid)
        if method == "state.add_task":
            txt = str(params.get("text") or "")
            due = str(params.get("due") or "")
            if self.demo:
                self.demo._tasks.insert(0, {"id": f"t_{len(self.demo._tasks)+1}", "text": txt, "due": due, "done": False, "created": 0})
                return {"ok": True, "tasks": self.demo._tasks}
            return self.storage.add_task(txt, due)
        if method == "state.toggle_task":
            tid = str(params.get("id") or "")
            if self.demo:
                for t in self.demo._tasks:
                    if t["id"] == tid:
                        t["done"] = not t["done"]
                return {"ok": True, "tasks": self.demo._tasks}
            return self.storage.toggle_task(tid)
        if method == "state.delete_task":
            tid = str(params.get("id") or "")
            if self.demo:
                self.demo._tasks = [t for t in self.demo._tasks if t["id"] != tid]
                return {"ok": True, "tasks": self.demo._tasks}
            return self.storage.delete_task(tid)
        if method == "screentime.get":
            rng = str(params.get("range") or "today")
            if self.demo:
                return self.demo.get_screentime(rng)
            return self.screentime.get_summary(rng)
        if method == "screentime.clear":
            if self.demo:
                return {"range": "today", "totalSeconds": 0, "daily": [], "apps": []}
            return self.screentime.clear()
        if method == "tools.recent_screenshots":
            if self.demo:
                return {"items": []}
            return {"items": self.storage.get_recent_screenshots()}
        if method == "tools.convert_file":
            if self.demo:
                return {"ok": True, "outputName": f"converted.{params.get('format', 'webp')}"}
            return await self.converter.convert(str(params.get("path") or ""), str(params.get("format") or "webp"))
        if method == "tools.pick_and_convert":
            fmt = str(params.get("format") or "webp")
            if self.demo:
                return {"ok": True, "outputName": f"demo-image.{fmt}"}
            picked = await self.converter.pick_file(self.dbus)
            if not picked.get("ok"):
                return picked
            return await self.converter.convert(str(picked.get("path") or ""), fmt)
        if method == "state.add_shelf":
            if self.demo:
                return {"ok": True, "shelf": self.demo._shelf}
            return self.storage.add_shelf_file(str(params.get("url") or ""))
        if method == "state.remove_shelf":
            if self.demo:
                return {"ok": True, "shelf": self.demo._shelf}
            return self.storage.remove_shelf_file(str(params.get("path") or ""))
        if method == "state.clear_shelf":
            if self.demo:
                return {"ok": True, "shelf": []}
            return self.storage.clear_shelf()

        # Screenshot & System Tools
        if method == "screenshot.capture":
            if self.demo:
                return {"ok": True, "backend": "demo"}
            return await self.portal.capture(str(params.get("mode") or "region"), int(params.get("delay") or 0))
        if method == "tools.open_path":
            if self.demo:
                return {"ok": True}
            return {"ok": open_path_or_url(str(params.get("path") or ""))}
        if method == "tools.open_url":
            if self.demo:
                return {"ok": True}
            url = str(params.get("url") or "")
            if not url.startswith(("https://", "http://")):
                return {"ok": False, "error": "invalid_scheme"}
            return {"ok": open_path_or_url(url)}
        if method == "window.state":
            if self.demo:
                return {"maximized": False, "fullscreen": False, "appId": "", "supported": True}
            return await self.window_state.detect()
        if method == "preview.inspect":
            path = str(params.get("path") or "")
            if self.demo:
                return self.demo.preview_file(path)
            return self.preview.inspect(path)
        if method == "tools.notify":
            if self.demo:
                return {"ok": True}
            title = str(params.get("title") or "ReyPanel")
            body = str(params.get("body") or "")
            return await self._send_desktop_notification(title, body)
        if method == "tools.run":
            if self.demo:
                return {"ok": True}
            return self._open_system_tool(str(params.get("action") or ""))

        # Privacy & Active Call
        if method == "privacy.status":
            if self.demo:
                return self.demo.get_privacy_state()
            self.privacy.set_ignored_camera_pid(self.extra_tools.mirror_pid())
            st, _ = await self.privacy.poll()
            return st

        # Opt-in Zero-Cloud LAN Beam (LocalSend-compatible discovery + QR Wi-Fi transfer)
        if method == "beam.state":
            if self.demo:
                return self.demo.get_beam_state()
            return self.lan_beam.get_state()
        if method == "beam.start":
            if self.demo:
                return self.demo.set_beam_running(True)
            return await self.lan_beam.start()
        if method == "beam.stop":
            if self.demo:
                return self.demo.set_beam_running(False)
            return await self.lan_beam.stop()
        if method == "beam.share_file":
            fp = str(params.get("path") or "")
            if self.demo:
                return self.demo.share_beam_file(fp)
            return await self.lan_beam.share_file(fp)

        # Live Activities (Builds, Coding Agents & External CLI/D-Bus API)
        if method == "activity.list":
            if self.demo:
                return {"items": self.demo.get_activities()}
            items, _, _ = self.activities.poll()
            return {"items": items}
        if method == "activity.set":
            res = self.activities.set_activity(
                str(params.get("id") or "custom"),
                str(params.get("title") or "Activity"),
                str(params.get("subtitle") or ""),
                float(params.get("progress") if params.get("progress") is not None else -1.0),
                str(params.get("icon") or "sparkle"),
                str(params.get("accent") or "#19e3eb"),
                int(params.get("ttlSec") or 300),
            )
            self.emit_event("activities", {"items": res["activities"]})
            return res
        if method == "activity.clear":
            res = self.activities.clear_activity(str(params.get("id") or ""))
            self.emit_event("activities", {"items": res["activities"]})
            return res

        # Extra Desktop Micro-Utilities: Eyedropper, Devly Offline Decoder, Webcam Mirror
        if method == "tools.pick_color":
            if self.demo:
                return {"ok": True, "hex": "#19E3EB", "rgb": "rgb(25, 227, 235)", "r": 25, "g": 227, "b": 235}
            res = await self.extra_tools.pick_screen_color()
            if res.get("ok") and res.get("hex"):
                await self.clipboard.copy_text(str(res["hex"]))
            return res
        if method == "tools.devly_decode":
            dec = decode_devly_snippet(str(params.get("text") or ""))
            return {"ok": dec is not None, "decoded": dec}
        if method == "mirror.start":
            if self.demo:
                return {"ok": True, "active": True, "demo": True}
            res = self.extra_tools.start_mirror()
            self.privacy.set_ignored_camera_pid(self.extra_tools.mirror_pid())
            return res
        if method == "mirror.stop":
            if self.demo:
                return {"ok": True, "active": False}
            res = self.extra_tools.stop_mirror()
            self.privacy.set_ignored_camera_pid(None)
            return res
        if method == "mirror.frame":
            if self.demo:
                return {"active": True, "ready": False, "url": ""}
            return self.extra_tools.mirror_frame()

        return {"ok": False, "error": f"unknown_method:{method}"}

    async def _send_desktop_notification(self, title: str, body: str) -> dict[str, Any]:
        """Send a non-intrusive desktop notification via org.freedesktop.Notifications D-Bus (or notify-send fallback)."""
        bus = await self.dbus.session()
        if bus is not None:
            try:
                intro = await bus.introspect("org.freedesktop.Notifications", "/org/freedesktop/Notifications")
                obj = bus.get_proxy_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications", intro)
                iface = obj.get_interface("org.freedesktop.Notifications")
                await iface.call_notify("ReyPanel", 0, "reypanel", title, body, [], {}, 5000)
                return {"ok": True}
            except Exception:
                pass
        import shutil
        if shutil.which("notify-send"):
            return {"ok": spawn_detached(["notify-send", "-a", "ReyPanel", title, body])}
        return {"ok": False}

    async def diagnostics(self, shell_mode: str = "", blur_protocol: str = "") -> dict[str, Any]:
        caps = default_capabilities_for(self.compositor).to_dict()
        if shell_mode:
            caps["shell_mode"] = shell_mode
        if blur_protocol:
            caps["blur_protocol"] = blur_protocol
        notif_owner = "demo" if self.demo_mode else await self.notifications.detect_owner()
        pwr = {"available": True} if self.demo_mode else await self.power.get_status()
        net = {"wifiAvailable": True} if self.demo_mode else await self.network.get_summary()
        bt = {"available": True} if self.demo_mode else await self.bt.get_bluetooth_state()
        return {
            "app": "reypanel",
            "version": __version__,
            "demoMode": self.demo_mode,
            "compositor": self.compositor,
            "capabilities": caps,
            "services": {
                "powerProfiles": bool(pwr.get("available")),
                "wifi": bool(net.get("wifiAvailable")),
                "bluetooth": bool(bt.get("available")),
                "ddcCi": self.brightness.has_ddc_access(),
                "clipboardBackend": self.clipboard.backend_name,
                "notificationsOwner": notif_owner,
                "notificationsDaemonOptIn": bool(self.config.get("notifications", "act_as_daemon", False)),
            },
            "privacy": {
                "offlineFirst": not any(
                    bool(self.config.get("online", k, False))
                    for k in ("weather_enabled", "auto_ip_location", "lyrics_enabled", "lyrics_translation_enabled", "track_duration_lookup")
                ),
                "onlineFlags": self.config.config.get("online", {}),
            },
            "xdg": {
                "config": str(self.paths.config_file),
                "configReadOnly": self.config.read_only,
                "data": str(self.paths.data_dir),
                "state": str(self.paths.state_dir),
                "cache": str(self.paths.cache_dir),
                "ipcSocket": str(self.paths.ipc_socket),
            },
        }

    async def serve_stdio(self) -> None:
        await self.startup()
        loop = asyncio.get_running_loop()
        reader = asyncio.StreamReader()
        protocol = asyncio.StreamReaderProtocol(reader)
        await loop.connect_read_pipe(lambda: protocol, sys.stdin)

        while True:
            raw = await reader.readline()
            if not raw:
                break
            line = raw.decode("utf-8", errors="ignore").strip()
            if not line:
                continue
            try:
                req = json.loads(line)
            except ValueError:
                continue
            req_id = req.get("id")
            method = str(req.get("method") or "")
            params = req.get("params") if isinstance(req.get("params"), dict) else {}
            try:
                result = await self.handle_call(method, params)
            except Exception as exc:
                result = {"ok": False, "error": str(exc)}
            resp = json.dumps({"id": req_id, "result": result}, ensure_ascii=False)
            sys.stdout.write(resp + "\n")
            sys.stdout.flush()


async def _amain() -> int:
    parser = argparse.ArgumentParser(description="ReyPanel async D-Bus backend daemon")
    parser.add_argument("--demo", action="store_true")
    parser.add_argument("--diagnostics", action="store_true")
    parser.add_argument("--shell-mode", default="")
    parser.add_argument("--blur-protocol", default="")
    args = parser.parse_args()

    daemon = ReyPanelDaemon(demo_mode=args.demo)
    try:
        if args.diagnostics:
            diag = await daemon.diagnostics(shell_mode=args.shell_mode, blur_protocol=args.blur_protocol)
            print(json.dumps(diag, indent=2, ensure_ascii=False))
            return 0
        await daemon.serve_stdio()
        return 0
    finally:
        await daemon.window_state.stop_kwin_watcher()
        daemon.shutdown()


def main() -> int:
    try:
        return asyncio.run(_amain())
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
