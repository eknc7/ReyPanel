# SPDX-License-Identifier: MIT
"""Deterministic offline Demo Mode (--demo / REYPANEL_DEMO=1) for safe screenshots and testing."""

from __future__ import annotations

import copy
import time
from typing import Any


class DemoBackend:
    """Provides anonymized, zero-hardware, zero-network state for ReyPanel --demo."""

    def __init__(self) -> None:
        self._monitors: list[dict[str, Any]] = [
            {
                "id": "DP-1",
                "output": "DP-1",
                "label": "Studio OLED 27\"",
                "brightness": 75,
                "hdrCapable": True,
                "hdr": False,
                "sdrNits": 250,
                "ddcAvailable": True,
                "backend": "demo",
            },
            {
                "id": "eDP-1",
                "output": "eDP-1",
                "label": "Built-in Display",
                "brightness": 60,
                "hdrCapable": False,
                "hdr": False,
                "sdrNits": 200,
                "ddcAvailable": False,
                "backend": "demo",
            },
        ]
        self._active_monitor: str = "DP-1"
        self._night_light: bool = False
        self._power_profile: str = "balanced"
        self._wifi_enabled: bool = True
        self._wifi_ssid: str = "Studio-WiFi-6E"
        self._bt_powered: bool = True
        self._volume: int = 64
        self._muted: bool = False
        self._mic_muted: bool = False
        self._caffeine: bool = False
        self._airplane: bool = False
        self._dnd: bool = False
        self._playing: bool = True
        self._position_us: int = 74_000_000
        self._length_us: int = 218_000_000
        self._lyrics_offset_ms: int = 0
        self._clipboard_paused: bool = False
        self._audio_rate: int = 96000
        self._force_rate: int = 0
        self._active_codec: str = "a2dp-sink-ldac"

        self._wifi_networks: list[dict[str, Any]] = [
            {"ssid": "Studio-WiFi-6E", "connected": True, "signal": 92, "secured": True, "saved": True},
            {"ssid": "Workspace-5G", "connected": False, "signal": 78, "secured": True, "saved": True},
            {"ssid": "Guest-Net", "connected": False, "signal": 54, "secured": False, "saved": False},
        ]
        self._bt_devices: list[dict[str, Any]] = [
            {"mac": "AA:BB:CC:11:22:33", "name": "Studio ANC Headphones", "connected": True, "battery": 74, "kind": "headset"},
            {"mac": "AA:BB:CC:44:55:66", "name": "Pro Wireless Mouse", "connected": True, "battery": 88, "kind": "mouse"},
            {"mac": "AA:BB:CC:77:88:99", "name": "Mechanical Keyboard", "connected": False, "battery": None, "kind": "keyboard"},
        ]
        self._notes: list[dict[str, Any]] = [
            {
                "id": "demo-welcome",
                "title": "Welcome to ReyPanel",
                "body": "ReyPanel v0.1.0 Demo Mode is active.\n\n• Zero hardware or network calls are made.\n• Try HDR/SDR toggle, brightness presets, and tabs freely.",
                "updated": int(time.time()),
            },
            {
                "id": "demo-shortcuts",
                "title": "Keybinds",
                "body": "Bind Super+D to:\n  reypanel toggle\n\nOpen a specific tab:\n  reypanel tab controls",
                "updated": int(time.time()) - 3600,
            },
        ]
        self._reminders: list[dict[str, Any]] = [
            {"id": "rem-1", "date": time.strftime("%Y-%m-%d"), "time": "15:00", "text": "Design review"},
            {"id": "rem-2", "date": time.strftime("%Y-%m-%d"), "time": "18:30", "text": "Release v0.1.0 checklist"},
        ]
        self._tasks: list[dict[str, Any]] = [
            {"id": "t-1", "text": "Verify Wayland LayerShellQt blur", "due": "18:00", "done": True, "created": int(time.time()) - 7200},
            {"id": "t-2", "text": "Record 20s demo video", "due": "20:00", "done": False, "created": int(time.time()) - 1800},
        ]
        self._shelf: list[dict[str, Any]] = [
            {"path": "/tmp/demo-screenshot.png", "name": "demo-screenshot.png", "isDir": False, "ext": "png"},
            {"path": "/tmp/release-notes.md", "name": "release-notes.md", "isDir": False, "ext": "md"},
        ]
        self._clipboard: list[dict[str, Any]] = [
            {"index": 0, "text": "reypanel toggle", "preview": "reypanel toggle", "kind": "text", "imagePath": "", "timestamp": int(time.time()) - 25, "pinned": True},
            {"index": 1, "text": "https://wayland.freedesktop.org/", "preview": "https://wayland.freedesktop.org/", "kind": "link", "imagePath": "", "timestamp": int(time.time()) - 180, "pinned": False},
            {"index": 2, "text": "ext-background-effect-v1", "preview": "ext-background-effect-v1", "kind": "text", "imagePath": "", "timestamp": int(time.time()) - 900, "pinned": False},
        ]
        self._notifications: list[dict[str, Any]] = [
            {"id": 1, "appName": "ReyPanel", "summary": "Demo Mode Active", "body": "All telemetry, network, and device values are anonymized."},
            {"id": 2, "appName": "System", "summary": "Display Ready", "body": "Studio OLED 27\" detected with 10-bit HDR capability."},
        ]

    def current_monitor(self) -> dict[str, Any]:
        for m in self._monitors:
            if m["id"] == self._active_monitor:
                return m
        return self._monitors[0]

    def get_capabilities(self) -> dict[str, Any]:
        m = self.current_monitor()
        return {
            "compositor": "demo",
            "session_type": "wayland",
            "layer_shell": True,
            "blur_protocol": "ext-background-effect-v1",
            "hdr": bool(m["hdrCapable"]),
            "sdr_nits": bool(m["hdrCapable"]),
            "night_light": True,
            "brightness": True,
            "ddc_ci": bool(m["ddcAvailable"]),
            "power_profiles": True,
            "wifi": True,
            "bluetooth": True,
            "system_battery": False,  # Desktop demo: system battery hidden cleanly
            "clipboard": True,
            "clipboard_backend": "demo",
            "screenshot_portal": True,
            "notifications_owner": "demo",
            "notifications_daemon_active": False,
        }

    def get_display_status(self) -> dict[str, Any]:
        m = self.current_monitor()
        peripherals = [
            {"name": d["name"], "percent": d["battery"], "kind": d["kind"]}
            for d in self._bt_devices
            if d["connected"] and d["battery"] is not None
        ]
        return {
            "monitors": copy.deepcopy(self._monitors),
            "activeMonitorId": m["id"],
            "displayId": m["id"],
            "label": m["label"],
            "output": m["output"],
            "brightness": m["brightness"],
            "hdrCapable": m["hdrCapable"],
            "hdr": m["hdr"],
            "sdrNits": m["sdrNits"],
            "ddcAvailable": m["ddcAvailable"],
            "nightLight": self._night_light,
            "powerProfile": self._power_profile,
            "wifiAvailable": True,
            "wifiEnabled": self._wifi_enabled,
            "wifiSsid": self._wifi_ssid if self._wifi_enabled else "",
            "wiredConnected": False,
            "btAvailable": True,
            "btPowered": self._bt_powered,
            "btDevices": peripherals,
            "systemBattery": None,
            "batteryDetails": {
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
            },
            "micMuted": self._mic_muted,
            "caffeine": self._caffeine,
            "airplane": self._airplane,
            "dnd": self._dnd,
        }

    def select_monitor(self, monitor_id: str) -> dict[str, Any]:
        for m in self._monitors:
            if m["id"] == monitor_id:
                self._active_monitor = monitor_id
                break
        return self.get_display_status()

    def set_brightness(self, percent: int, monitor_id: str = "") -> dict[str, Any]:
        if monitor_id:
            self._active_monitor = monitor_id
        m = self.current_monitor()
        m["brightness"] = max(5, min(100, int(percent)))
        return {"ok": True, "brightness": m["brightness"], "monitorId": m["id"]}

    def set_sdr_nits(self, nits: int, monitor_id: str = "") -> dict[str, Any]:
        if monitor_id:
            self._active_monitor = monitor_id
        m = self.current_monitor()
        m["sdrNits"] = max(50, min(600, int(nits)))
        return {"ok": True, "sdrNits": m["sdrNits"]}

    def toggle_hdr(self, enabled: bool, monitor_id: str = "") -> dict[str, Any]:
        if monitor_id:
            self._active_monitor = monitor_id
        m = self.current_monitor()
        if not m["hdrCapable"]:
            return {"ok": False, "hdr": False, "reason": "unsupported"}
        m["hdr"] = bool(enabled)
        return {"ok": True, "hdr": m["hdr"]}

    def toggle_night_light(self) -> dict[str, Any]:
        self._night_light = not self._night_light
        return {"ok": True, "nightLight": self._night_light}

    def cycle_power_profile(self) -> dict[str, Any]:
        order = ["power-saver", "balanced", "performance"]
        self._power_profile = order[(order.index(self._power_profile) + 1) % len(order)]
        return {"ok": True, "powerProfile": self._power_profile}

    def get_audio_info(self) -> dict[str, Any]:
        codecs = [
            {"id": "a2dp-sink", "codecKey": "sbc", "label": "SBC", "sub": "328k", "active": self._active_codec == "a2dp-sink"},
            {"id": "a2dp-sink-sbc_xq", "codecKey": "sbc_xq", "label": "SBC-XQ", "sub": "551k", "active": self._active_codec == "a2dp-sink-sbc_xq"},
            {"id": "a2dp-sink-aac", "codecKey": "aac", "label": "AAC", "sub": "", "active": self._active_codec == "a2dp-sink-aac"},
            {"id": "a2dp-sink-ldac", "codecKey": "ldac", "label": "LDAC", "sub": "", "active": self._active_codec == "a2dp-sink-ldac"},
        ]
        active_item = next((c for c in codecs if c["active"]), codecs[-1])
        ldac_q = getattr(self, "_ldac_quality", "auto")
        return {
            "sinkName": "bluez_output.demo",
            "sinkDesc": "Studio ANC Headphones",
            "volume": self._volume,
            "muted": self._muted,
            "micMuted": self._mic_muted,
            "isBluetooth": True,
            "cardName": "bluez_card.demo",
            "activeProfile": self._active_codec,
            "activeCodec": active_item["label"],
            "activeCodecKey": active_item["codecKey"],
            "codecs": codecs,
            "ldacActive": active_item["codecKey"] == "ldac",
            "ldacSupported": True,
            "ldacQuality": ldac_q,
            "actualRate": self._audio_rate,
            "forceRate": self._force_rate,
            "rates": [44100, 48000, 96000],
            "sampleFormat": "s24le",
            "headsetBattery": 74,
        }

    def set_ldac_quality(self, quality: str) -> dict[str, Any]:
        q = (quality or "auto").strip().lower()
        self._ldac_quality = q if q in ("auto", "sq", "hq") else "auto"
        info = self.get_audio_info()
        info["ok"] = True
        return info

    def set_volume(self, percent: int) -> dict[str, Any]:
        self._volume = max(0, min(100, int(percent)))
        self._muted = False
        return self.get_audio_info()

    def toggle_mute(self) -> dict[str, Any]:
        self._muted = not self._muted
        return self.get_audio_info()

    def set_codec(self, profile_id: str) -> dict[str, Any]:
        self._active_codec = profile_id
        return self.get_audio_info()

    def set_rate(self, rate_hz: int) -> dict[str, Any]:
        self._force_rate = int(rate_hz)
        self._audio_rate = 96000 if rate_hz == 0 else int(rate_hz)
        return self.get_audio_info()

    def get_wifi_details(self) -> dict[str, Any]:
        if not self._wifi_enabled or not self._wifi_ssid:
            return {"connected": False, "kind": "none", "ssid": "", "interface": "wlan0", "ipv4Dns": []}
        return {
            "connected": True,
            "kind": "wifi",
            "ssid": self._wifi_ssid,
            "interface": "wlan0",
            "connectionId": self._wifi_ssid,
            "signal": 92,
            "security": "WPA3-SAE",
            "bitrateMbps": 866,
            "frequencyMhz": 5200,
            "frequencyGhz": "5.2 GHz",
            "channel": 40,
            "bssid": "AA:BB:CC:DD:EE:01",
            "macAddress": "AA:BB:CC:10:20:30",
            "ipv4Address": "192.168.1.42",
            "ipv4Prefix": 24,
            "ipv4Netmask": "255.255.255.0",
            "ipv4Gateway": "192.168.1.1",
            "ipv4Dns": ["1.1.1.1", "9.9.9.9"],
            "ipv6Address": "fe80::1a2b:3c4d:5e6f",
            "rxBps": 148000.0,
            "txBps": 24500.0,
            "hotspotActive": False,
        }

    def get_wifi_qr(self) -> dict[str, Any]:
        from reypanel.core.qr import encode_qr_matrix

        mat = encode_qr_matrix(f"WIFI:T:WPA;S:{self._wifi_ssid or 'Studio-WiFi-6E'};P:demo-passphrase;;")
        return {
            "ok": True,
            "ssid": self._wifi_ssid or "Studio-WiFi-6E",
            "security": "WPA3-SAE",
            "hasPassword": True,
            "size": len(mat),
            "matrix": ["".join("1" if c else "0" for c in row) for row in mat],
        }

    def get_audio_mixer(self) -> dict[str, Any]:
        return {
            "sinks": [
                {"name": "bluez_output.demo", "desc": "Studio ANC Headphones", "volume": self._volume, "muted": self._muted, "isDefault": True, "isBluetooth": True},
                {"name": "alsa_output.demo", "desc": "Built-in Speakers", "volume": 50, "muted": False, "isDefault": False, "isBluetooth": False},
            ],
            "sources": [
                {"name": "alsa_input.demo", "desc": "Built-in Microphone", "volume": 72, "muted": self._mic_muted, "isDefault": True},
            ],
            "streams": [
                {"id": 1, "appName": "Music Player", "mediaName": "Midnight Glass", "volume": 85, "muted": False},
                {"id": 2, "appName": "Browser", "mediaName": "Playback", "volume": 60, "muted": False},
            ],
        }

    def get_media_state(self) -> dict[str, Any]:
        return {
            "hasPlayer": True,
            "isPlaying": self._playing,
            "title": "Midnight Glass",
            "artist": "Wayland Synth",
            "album": "Liquid Horizons",
            "artUrl": "",
            "artAccent": "#8b7bff",
            "artSurface": "#1d1838",
            "artSurfaceAlt": "#110d24",
            "identity": "Music Player",
            "positionUs": self._position_us,
            "lengthUs": self._length_us,
            "canSeek": True,
            "canPlay": True,
            "canPause": True,
            "canGoNext": True,
            "canGoPrevious": True,
            "players": [
                {"id": "demo.music", "identity": "Music Player", "isPlaying": self._playing},
            ],
            "activePlayerId": "demo.music",
        }

    def get_demo_lyrics(self) -> dict[str, Any]:
        return {
            "found": True,
            "synced": True,
            "instrumental": False,
            "title": "Midnight Glass",
            "artist": "Wayland Synth",
            "cacheKey": "midnight glass|wayland synth",
            "offsetMs": self._lyrics_offset_ms,
            "srcLang": "en",
            "lines": [
                {"timeMs": 60000, "text": "Soft light across the midnight screen"},
                {"timeMs": 70000, "text": "Frames glide smoothly in between"},
                {"timeMs": 80000, "text": "Pure glass floating above the stream"},
                {"timeMs": 92000, "text": "Silent power in a quiet machine"},
            ],
            "translations": {},
        }

    def translate_demo_lyrics(self, target_lang: str = "auto") -> dict[str, Any]:
        lang = (target_lang or "en").strip().lower()[:2]
        if lang in ("en", ""):
            return {"ok": True, "srcLang": "en", "targetLang": "en", "translatedLines": [], "alreadyTargetLang": True}
        samples = {
            "tr": [
                "Gece yarısı ekranında yumuşak bir ışık",
                "Kareler pürüzsüzce süzülür aradan",
                "Akışın üzerinde süzülen saf cam",
                "Sessiz bir makinede dingin güç",
            ],
            "de": [
                "Sanftes Licht über dem Mitternachtsbildschirm",
                "Bilder gleiten nahtlos dazwischen",
                "Reines Glas schwebt über dem Strom",
                "Leise Kraft in einer stillen Maschine",
            ],
            "fr": [
                "Douce lumière sur l'écran de minuit",
                "Les images glissent doucement entre elles",
                "Verre pur flottant au-dessus du flux",
                "Puissance silencieuse dans une machine calme",
            ],
            "es": [
                "Luz suave sobre la pantalla de medianoche",
                "Los fotogramas se deslizan con fluidez",
                "Cristal puro flotando sobre la corriente",
                "Poder silencioso en una máquina tranquila",
            ],
        }
        tr_lines = samples.get(lang, samples["tr"])
        return {
            "ok": True,
            "srcLang": "en",
            "targetLang": lang,
            "translatedLines": tr_lines,
            "alreadyTargetLang": False,
        }

    def translate_demo_text(self, text: str, target_lang: str = "auto") -> dict[str, Any]:
        lang = (target_lang or "en").strip().lower()[:2]
        return {
            "ok": True,
            "srcLang": "en",
            "targetLang": lang,
            "translatedText": f"[{lang.upper()}] {text}",
            "alreadyTargetLang": lang == "en",
        }

    def get_telemetry(self) -> dict[str, Any]:
        return {
            "cpu": 18,
            "cpuFreqGhz": 3.45,
            "cpuPhys": 8,
            "cpuLog": 16,
            "cpuTemp": 49,
            "ram": 42,
            "ramUsedGb": 13.4,
            "ramTotalGb": 32.0,
            "ramAvailGb": 18.6,
            "swapUsedGb": 0.0,
            "gpuAvailable": True,
            "gpuSleeping": True,
            "gpu": 0,
            "gpuTemp": 0,
            "gpuVramUsedGb": 0.0,
            "gpuVramTotalGb": 8.0,
            "gpuPowerW": 0.0,
            "gpuClockMhz": 0,
            "gpuName": "Discrete GPU",
            "npuAvailable": True,
            "npu": 0,
            "npuName": "AI NPU",
            "npuState": "suspended",
            "diskMbs": 12.4,
            "diskReadMbs": 8.2,
            "diskWriteMbs": 4.2,
            "diskUsedGb": 214,
            "diskTotalGb": 1000,
            "nvmeTemp": 38,
            "netMbs": 1.8,
            "netDownBps": 1_550_000,
            "netUpBps": 320_000,
            "netTotalDownBytes": 4_200_000_000,
            "netTotalUpBytes": 920_000_000,
            "uptimeSec": 14820,
            "procCount": 212,
            "procs": [
                {"pid": 1024, "name": "wayland-compositor", "cpu": 4.2, "memMb": 310.0},
                {"pid": 2048, "name": "browser", "cpu": 6.8, "memMb": 1420.5},
                {"pid": 3072, "name": "reypanel", "cpu": 0.4, "memMb": 48.2},
                {"pid": 4096, "name": "pipewire", "cpu": 0.9, "memMb": 36.0},
            ],
        }

    def get_drives(self) -> dict[str, Any]:
        return {
            "drives": [
                {"label": "/", "mount": "/", "freeGb": 786, "totalGb": 1000, "percent": 21},
                {"label": "Data", "mount": "/mnt/data", "freeGb": 1420, "totalGb": 2000, "percent": 29},
            ]
        }

    def get_weather(self) -> dict[str, Any]:
        return {
            "enabled": True,
            "city": "Zurich",
            "isAuto": False,
            "savedCities": [{"name": "Zurich", "lat": 47.3769, "lon": 8.5417}],
            "temp": 19,
            "feelsLike": 18,
            "wmoCode": 2,
            "icon": "partly",
            "todayMin": 12,
            "todayMax": 22,
            "forecast": [
                {"weekday": 1, "icon": "sun", "min": 13, "max": 24},
                {"weekday": 2, "icon": "partly", "min": 11, "max": 20},
                {"weekday": 3, "icon": "rain", "min": 9, "max": 16},
            ],
        }

    def get_wifi_list(self) -> dict[str, Any]:
        return {"available": True, "enabled": self._wifi_enabled, "networks": copy.deepcopy(self._wifi_networks)}

    def get_bt_list(self) -> dict[str, Any]:
        return {"available": True, "powered": self._bt_powered, "devices": copy.deepcopy(self._bt_devices)}

    def get_clipboard(self) -> dict[str, Any]:
        return {
            "available": True,
            "paused": self._clipboard_paused,
            "backend": "demo",
            "items": copy.deepcopy(self._clipboard),
        }

    def get_notifications(self) -> dict[str, Any]:
        return {
            "daemonActive": False,
            "owner": "demo",
            "items": copy.deepcopy(self._notifications),
        }

    def get_state(self) -> dict[str, Any]:
        return {
            "notes": copy.deepcopy(self._notes),
            "reminders": copy.deepcopy(self._reminders),
            "tasks": copy.deepcopy(self._tasks),
            "shelf": copy.deepcopy(self._shelf),
            "lastPlayed": {
                "title": "Midnight Glass",
                "artist": "Wayland Synth",
                "artUrl": "",
                "identity": "Music Player",
            },
        }

    def get_screentime(self, range_mode: str = "today") -> dict[str, Any]:
        daily = [
            {"date": "2026-12-23", "weekday": 2, "seconds": 4200, "isToday": False},
            {"date": "2026-12-24", "weekday": 3, "seconds": 7800, "isToday": False},
            {"date": "2026-12-25", "weekday": 4, "seconds": 5400, "isToday": False},
            {"date": "2026-12-26", "weekday": 5, "seconds": 14400, "isToday": False},
            {"date": "2026-12-27", "weekday": 6, "seconds": 3600, "isToday": False},
            {"date": "2026-12-28", "weekday": 0, "seconds": 6120, "isToday": False},
            {"date": "2026-12-29", "weekday": 1, "seconds": 5100, "isToday": True},
        ]
        apps = [
            {"name": "Code Editor", "seconds": 2700, "fraction": 1.0},
            {"name": "Web Browser", "seconds": 1500, "fraction": 0.56},
            {"name": "Terminal", "seconds": 900, "fraction": 0.33},
        ]
        total = sum(d["seconds"] for d in daily) if range_mode == "7d" else daily[-1]["seconds"]
        return {"range": range_mode, "totalSeconds": total, "daily": daily, "apps": apps}

    def search_items(self, query: str) -> dict[str, Any]:
        catalog = [
            {"type": "app", "name": "Terminal", "subtitle": "System terminal", "target": "", "icon": "terminal"},
            {"type": "app", "name": "Files", "subtitle": "File manager", "target": "", "icon": "folder"},
            {"type": "app", "name": "Web Browser", "subtitle": "Browse the web", "target": "", "icon": "app"},
            {"type": "file", "name": "release-notes.md", "subtitle": "Documents", "target": "", "icon": "document"},
        ]
        q = query.strip().lower()
        items = [it for it in catalog if not q or q in it["name"].lower() or q in it["subtitle"].lower()]
        return {
            "items": items,
            "mode": "search" if q else "recent",
        }

    def preview_file(self, path_or_url: str) -> dict[str, Any]:
        name = path_or_url.split("/")[-1] or "release-notes.md"
        return {
            "ok": True,
            "path": path_or_url or "/tmp/release-notes.md",
            "url": "",
            "name": name,
            "parentDir": "/tmp",
            "isDir": False,
            "kind": "text",
            "sizeBytes": 412,
            "sizeLabel": "412 B",
            "mtimeLabel": "2026-12-29 18:30",
            "mime": "text/markdown",
            "textPreview": "# ReyPanel v0.1.0\n\n- Native Wayland Dynamic Island (LayerShellQt + blur)\n- Natural-language reminders (EN + TR)\n- Anti-overlap Thin-Line mode over maximized windows\n- Drag-to-Shelf & Quick Preview (Space)\n- Optional opt-in Glass Dock\n",
            "dirItems": [],
        }

    def get_privacy_state(self) -> dict[str, Any]:
        return {"micActive": False, "micApps": [], "camActive": False, "camApps": [], "inCall": False, "callApp": "", "callDurationSec": 0, "pulse": None}

    def get_beam_state(self) -> dict[str, Any]:
        running = bool(getattr(self, "_beam_running", False))
        return {
            "running": running,
            "ip": "192.168.1.42",
            "port": 53317,
            "receiveUrl": "http://192.168.1.42:53317/beam/demo/" if running else "",
            "qrSize": 0,
            "qrMatrix": [],
            "peers": [{"id": "demo-phone", "alias": "Phone (LocalSend)", "ip": "192.168.1.88", "port": 53317, "deviceType": "mobile"}] if running else [],
            "transfers": [],
        }

    def set_beam_running(self, on: bool) -> dict[str, Any]:
        self._beam_running = bool(on)
        return self.get_beam_state()

    def share_beam_file(self, path: str) -> dict[str, Any]:
        from reypanel.core.qr import encode_qr_matrix
        self._beam_running = True
        url = "http://192.168.1.42:53317/dl/demo/sample.png"
        mat = encode_qr_matrix(url)
        fname = (path or "sample.png").split("/")[-1] or "sample.png"
        return {
            "ok": True,
            "name": fname,
            "url": url,
            "qrSize": len(mat),
            "qrMatrix": ["".join("1" if c else "0" for c in row) for row in mat],
            "state": self.get_beam_state(),
        }

    def get_activities(self) -> list[dict[str, Any]]:
        return []
