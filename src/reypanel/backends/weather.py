# SPDX-License-Identifier: MIT
"""Strict opt-in Weather backend (Open-Meteo + HTTPS-only ipwho.is, zero default network traffic)."""

from __future__ import annotations

import asyncio
import datetime
import json
import time
import urllib.parse
import urllib.request
from typing import Any

from reypanel.core.config import ConfigManager
from reypanel.core.xdg import XdgPaths

from .storage import StorageBackend

USER_AGENT = "ReyPanel/0.1.0 (https://github.com/reypanel/reypanel)"


def wmo_to_icon(code: int) -> str:
    if code == 0:
        return "sun"
    if code in (1, 2):
        return "partly"
    if code in (3, 45, 48):
        return "cloud"
    if code in (51, 53, 55, 61, 63, 65, 80, 81, 82):
        return "rain"
    if code in (71, 73, 75):
        return "snow"
    if code in (95, 96, 99):
        return "storm"
    return "partly"


def _fetch_json(url: str, timeout: float = 4.0) -> Any:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


class WeatherBackend:
    """Offline by default; makes HTTPS requests only when [online] weather_enabled = true."""

    def __init__(self, config: ConfigManager, storage: StorageBackend, paths: XdgPaths) -> None:
        self.config = config
        self.storage = storage
        self.paths = paths

    def _is_enabled(self) -> bool:
        return bool(self.config.get("online", "weather_enabled", False))

    def _is_auto_ip_enabled(self) -> bool:
        return bool(self.config.get("online", "auto_ip_location", False))

    def _offline_payload(self) -> dict[str, Any]:
        st = self.storage.get_weather_prefs()
        return {
            "enabled": False,
            "city": st.get("city", ""),
            "isAuto": st.get("weatherMode") == "auto",
            "savedCities": st.get("savedCities", []),
            "temp": "--",
            "feelsLike": "--",
            "wmoCode": -1,
            "icon": "partly",
            "todayMin": "--",
            "todayMax": "--",
            "forecast": [],
        }

    async def detect_auto_location(self) -> dict[str, Any] | None:
        if not (self._is_enabled() and self._is_auto_ip_enabled()):
            return None
        try:
            data = await asyncio.to_thread(_fetch_json, "https://ipwho.is/", 3.5)
            if data.get("success") and data.get("latitude") is not None:
                return {
                    "city": data.get("city") or data.get("region") or "",
                    "lat": float(data["latitude"]),
                    "lon": float(data["longitude"]),
                }
        except Exception:
            pass
        return None

    async def get_weather(self, force: bool = False) -> dict[str, Any]:
        if not self._is_enabled():
            return self._offline_payload()

        prefs = self.storage.get_weather_prefs()
        mode = prefs.get("weatherMode", "manual")
        lat = float(prefs.get("lat") or 0.0)
        lon = float(prefs.get("lon") or 0.0)
        city = str(prefs.get("city") or "")

        if mode == "auto" and self._is_auto_ip_enabled() and (force or not city or (lat == 0.0 and lon == 0.0)):
            loc = await self.detect_auto_location()
            if loc:
                city, lat, lon = loc["city"], loc["lat"], loc["lon"]
                self.storage.save_weather_prefs(city, lat, lon, "auto")

        cache_file = self.paths.weather_cache
        if not force and cache_file.exists():
            try:
                cached = json.loads(cache_file.read_text(encoding="utf-8"))
                if time.time() - cached.get("ts", 0) < 900 and cached.get("city") == city:
                    cached["enabled"] = True
                    cached["savedCities"] = prefs.get("savedCities", [])
                    return cached
            except Exception:
                pass

        if lat == 0.0 and lon == 0.0:
            payload = self._offline_payload()
            payload["enabled"] = True
            return payload

        url = (
            f"https://api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}"
            "&current=temperature_2m,apparent_temperature,weather_code"
            "&daily=weather_code,temperature_2m_max,temperature_2m_min"
            "&timezone=auto&forecast_days=4"
        )
        try:
            raw = await asyncio.to_thread(_fetch_json, url, 4.0)
            cur = raw["current"]
            daily = raw["daily"]
            wmo = int(cur.get("weather_code", 0))
            forecast: list[dict[str, Any]] = []
            for i in range(1, min(4, len(daily["time"]))):
                dt_obj = datetime.date.fromisoformat(daily["time"][i])
                f_wmo = int(daily["weather_code"][i])
                forecast.append(
                    {
                        "weekday": dt_obj.weekday(),
                        "icon": wmo_to_icon(f_wmo),
                        "min": round(daily["temperature_2m_min"][i]),
                        "max": round(daily["temperature_2m_max"][i]),
                    }
                )
            res = {
                "ts": int(time.time()),
                "enabled": True,
                "city": city,
                "isAuto": mode == "auto",
                "savedCities": prefs.get("savedCities", []),
                "temp": round(cur["temperature_2m"]),
                "feelsLike": round(cur["apparent_temperature"]),
                "wmoCode": wmo,
                "icon": wmo_to_icon(wmo),
                "todayMin": round(daily["temperature_2m_min"][0]),
                "todayMax": round(daily["temperature_2m_max"][0]),
                "forecast": forecast,
            }
            self.paths.ensure_writable_dirs()
            cache_file.write_text(json.dumps(res, ensure_ascii=False), encoding="utf-8")
            return res
        except Exception:
            payload = self._offline_payload()
            payload["enabled"] = True
            return payload

    async def search_cities(self, query: str, lang: str = "en") -> dict[str, Any]:
        if not self._is_enabled():
            return {"cities": [], "offline": True}
        q = query.strip()
        if len(q) < 2:
            return {"cities": []}
        safe_lang = re.sub(r"[^a-z]", "", (lang or "en").lower())[:2] or "en"
        url = f"https://geocoding-api.open-meteo.com/v1/search?name={urllib.parse.quote(q)}&count=6&language={safe_lang}&format=json"
        try:
            raw = await asyncio.to_thread(_fetch_json, url, 4.0)
            cities = []
            for r in raw.get("results", []):
                admin = r.get("admin1", "")
                cc = r.get("country_code", "")
                sub = f"{admin}, {cc}" if admin and admin != r.get("name") else r.get("country", cc)
                cities.append({"name": r.get("name", ""), "subtitle": sub, "lat": r["latitude"], "lon": r["longitude"]})
            return {"cities": cities}
        except Exception:
            return {"cities": []}


import re  # noqa: E402
