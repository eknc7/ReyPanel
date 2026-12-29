# SPDX-License-Identifier: MIT
"""Read-only safe, hot-reloadable TOML configuration and theme colors for ReyPanel."""

from __future__ import annotations

import copy
import errno
import os
import tomllib
from pathlib import Path
from typing import Any

from .xdg import XdgPaths, get_xdg_paths

DEFAULT_CONFIG: dict[str, Any] = {
    "general": {
        "language": "auto",  # "auto" | "en" | "tr" | "de" | "fr" | "es" | "pt" | "it" | "ru" | "ja" | "ko" | "zh"
        "default_tab": "controls",
        "show_idle_pill": False,
        "hover_to_open": False,
        "over_maximized": "dodge",  # "dodge" | "normal" | "thin_line" | "hide"
        "hide_in_fullscreen": True,
        "show_date_in_pill": True,
        "show_brightness_in_pill": True,
        "unload_tabs_after_sec": 20,
        "privacy_monitor_enabled": True,
        "hw_popups_enabled": True,
        "build_monitor_enabled": True,
        "eye_break_enabled": False,
        "eye_break_interval_min": 20,
    },
    "appearance": {
        "opacity": 0.94,
        "enable_blur": True,
        "seekbar_style": "vernier",  # "vernier" | "neon" | "glass"
    },
    "online": {
        # Strict Offline-First policy: ZERO outbound network traffic by default.
        "weather_enabled": False,
        "auto_ip_location": False,
        "lyrics_enabled": False,
        "lyrics_translation_enabled": False,
        "lyrics_translation_endpoint": "",  # Optional user-supplied LibreTranslate URL
        "lyrics_translation_target": "auto",
        "track_duration_lookup": False,
    },
    "notifications": {
        # Opt-in only: prevents hijacking org.freedesktop.Notifications from Dunst/Mako/SwayNC/KDE/GNOME.
        "act_as_daemon": False,
        "max_history": 25,
    },
    "lan_beam": {
        # Opt-in zero-cloud local Wi-Fi file beam (binds local socket only when enabled)
        "enabled": False,
    },
    "display": {
        "night_light_kelvin": 4000,
        "night_light_day_kelvin": 6500,
        "night_light_command": "",  # Optional custom hook for unsupported compositors
        "ddc_debounce_ms": 200,
    },
    "screenshot": {
        "prefer_portal": True,  # Uses org.freedesktop.portal.Screenshot with parent_window=""
        "fallback_tool": "auto",  # "auto" | "grim-slurp" | "portal"
    },
    "clipboard": {
        "max_items": 30,
        "ignore_secrets": True,
        "paused": False,
    },
    "tools": {
        "terminal": "",  # Empty = auto-detect ($TERMINAL, kitty, foot, alacritty, wezterm, etc.)
        "file_manager": "",  # Empty = xdg-open
        "system_monitor": "",  # Empty = auto-detect
        "display_settings": "",  # Empty = compositor-appropriate settings
    },
    "ai": {
        # Static quick-launch bookmarks (zero background requests; opened only on explicit user click).
        "services": [
            {"name": "ChatGPT", "url": "https://chatgpt.com", "badge": "✦", "tint": "#30d158"},
            {"name": "Claude", "url": "https://claude.ai", "badge": "✳", "tint": "#ff9f0a"},
            {"name": "Gemini", "url": "https://gemini.google.com", "badge": "◆", "tint": "#0a84ff"},
            {"name": "Perplexity", "url": "https://www.perplexity.ai", "badge": "⌘", "tint": "#64d2ff"},
            {"name": "Copilot", "url": "https://copilot.microsoft.com", "badge": "◈", "tint": "#bf5af2"},
            {"name": "Grok", "url": "https://grok.com", "badge": "⊘", "tint": "#f5f5f7"},
            {"name": "DeepSeek", "url": "https://chat.deepseek.com", "badge": "◉", "tint": "#5e5ce6"},
            {"name": "Mistral", "url": "https://chat.mistral.ai", "badge": "▤", "tint": "#ff9f0a"},
            {"name": "NotebookLM", "url": "https://notebooklm.google.com", "badge": "◎", "tint": "#64d2ff"},
            {"name": "HuggingChat", "url": "https://huggingface.co/chat", "badge": "✧", "tint": "#ffd60a"},
        ],
    },
}

DEFAULT_COLORS: dict[str, str] = {
    "surface": "#181a20",
    "surface_alt": "#22252e",
    "card_bg": "#18ffffff",
    "card_hover": "#26ffffff",
    "card_border": "#22ffffff",
    "pill_bg": "#e612141a",
    "text_primary": "#f5f5f7",
    "text_secondary": "#c7c7cc",
    "text_muted": "#98989d",
    "text_dim": "#6e6e73",
    "accent": "#19e3eb",
    "accent_soft": "#2c19e3eb",
    "accent_cyan": "#64e8f8",
    "warning": "#ff9f0a",
    "danger": "#ff453a",
    "success": "#30d158",
    "purple": "#bf5af2",
    "notes_accent": "#ffd60a",
}


def _deep_merge(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    out = copy.deepcopy(base)
    for k, v in override.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = v
    return out


def _format_toml_value(val: Any) -> str:
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, int):
        return str(val)
    if isinstance(val, float):
        return f"{val:.3f}".rstrip("0").rstrip(".") or "0.0"
    if isinstance(val, str):
        escaped = val.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'
    if isinstance(val, list):
        if not val:
            return "[]"
        if all(not isinstance(item, dict) for item in val):
            return "[" + ", ".join(_format_toml_value(i) for i in val) + "]"
    return '""'


def dump_toml(data: dict[str, Any]) -> str:
    lines: list[str] = ["# ReyPanel configuration (auto-reloaded on save)"]
    for section, values in data.items():
        if not isinstance(values, dict):
            continue
        lines.append("")
        lines.append(f"[{section}]")
        list_of_tables: list[tuple[str, list[dict[str, Any]]]] = []
        for k, v in values.items():
            if isinstance(v, list) and v and all(isinstance(i, dict) for i in v):
                list_of_tables.append((k, v))
            else:
                lines.append(f"{k} = {_format_toml_value(v)}")
        for k, items in list_of_tables:
            for item in items:
                lines.append("")
                lines.append(f"[[{section}.{k}]]")
                for ik, iv in item.items():
                    lines.append(f"{ik} = {_format_toml_value(iv)}")
    lines.append("")
    return "\n".join(lines)


def is_path_read_only(path: Path) -> bool:
    """Detect read-only files or Nix /nix/store symlinks safely."""
    try:
        if path.is_symlink():
            resolved = path.resolve()
            if str(resolved).startswith("/nix/store/"):
                return True
            if resolved.exists() and not os.access(resolved, os.W_OK):
                return True
        if path.exists():
            return not os.access(path, os.W_OK)
        parent = path.parent
        if parent.exists():
            return not os.access(parent, os.W_OK)
    except OSError:
        return True
    return False


class ConfigManager:
    """Manages config.toml and colors.toml with hot reload and read-only safety."""

    def __init__(self, paths: XdgPaths | None = None) -> None:
        self.paths = paths or get_xdg_paths()
        self._config: dict[str, Any] = copy.deepcopy(DEFAULT_CONFIG)
        self._colors: dict[str, str] = copy.deepcopy(DEFAULT_COLORS)
        self._config_mtime: float = 0.0
        self._colors_mtime: float = 0.0
        self.read_only: bool = False
        self.reload()

    @property
    def config(self) -> dict[str, Any]:
        return self._config

    @property
    def colors(self) -> dict[str, str]:
        return self._colors

    def reload(self) -> bool:
        """Reload config.toml and colors.toml if present. Returns True if changed."""
        changed = False
        cfg_file = self.paths.config_file
        self.read_only = is_path_read_only(cfg_file)

        if cfg_file.exists():
            try:
                st = cfg_file.stat()
                if st.st_mtime != self._config_mtime:
                    parsed = tomllib.loads(cfg_file.read_text(encoding="utf-8"))
                    self._config = _deep_merge(DEFAULT_CONFIG, parsed)
                    self._config_mtime = st.st_mtime
                    changed = True
            except (OSError, tomllib.TOMLDecodeError):
                pass
        else:
            self._config = copy.deepcopy(DEFAULT_CONFIG)

        col_file = self.paths.colors_file
        if col_file.exists():
            try:
                st = col_file.stat()
                if st.st_mtime != self._colors_mtime:
                    parsed = tomllib.loads(col_file.read_text(encoding="utf-8"))
                    flat: dict[str, str] = {}
                    for k, v in parsed.items():
                        if isinstance(v, dict):
                            for sk, sv in v.items():
                                if isinstance(sv, str):
                                    flat[sk] = sv
                        elif isinstance(v, str):
                            flat[k] = v
                    merged = copy.deepcopy(DEFAULT_COLORS)
                    merged.update(flat)
                    self._colors = merged
                    self._colors_mtime = st.st_mtime
                    changed = True
            except (OSError, tomllib.TOMLDecodeError):
                pass
        else:
            self._colors = copy.deepcopy(DEFAULT_COLORS)

        return changed

    def save(self) -> bool:
        """Persist config.toml atomically; gracefully no-ops when config is read-only (Nix)."""
        cfg_file = self.paths.config_file
        if is_path_read_only(cfg_file):
            self.read_only = True
            return False
        try:
            cfg_file.parent.mkdir(parents=True, exist_ok=True)
            tmp = cfg_file.with_suffix(".toml.tmp")
            tmp.write_text(dump_toml(self._config), encoding="utf-8")
            tmp.replace(cfg_file)
            self._config_mtime = cfg_file.stat().st_mtime
            self.read_only = False
            return True
        except OSError as exc:
            if exc.errno in (errno.EACCES, errno.EROFS, errno.EPERM):
                self.read_only = True
            return False

    def set_value(self, section: str, key: str, value: Any, persist: bool = True) -> bool:
        self._config.setdefault(section, {})[key] = value
        if persist:
            return self.save()
        return True

    def set_accent(self, accent_hex: str, persist: bool = True) -> bool:
        clean = accent_hex.strip()
        if not (len(clean) == 7 and clean.startswith("#")):
            return False
        try:
            int(clean[1:], 16)
        except ValueError:
            return False
        r = int(clean[1:3], 16)
        g = int(clean[3:5], 16)
        b = int(clean[5:7], 16)
        lr = min(255, int(r + (255 - r) * 0.35))
        lg = min(255, int(g + (255 - g) * 0.35))
        lb = min(255, int(b + (255 - b) * 0.35))
        self._colors["accent"] = clean
        self._colors["accent_soft"] = f"#2c{clean[1:]}"
        self._colors["accent_cyan"] = f"#{lr:02x}{lg:02x}{lb:02x}"
        if not persist:
            return True
        col_file = self.paths.colors_file
        if is_path_read_only(col_file):
            self.read_only = True
            return False
        try:
            col_file.parent.mkdir(parents=True, exist_ok=True)
            tmp = col_file.with_suffix(".toml.tmp")
            tmp.write_text(dump_toml({"colors": self._colors}), encoding="utf-8")
            tmp.replace(col_file)
            self._colors_mtime = col_file.stat().st_mtime
            return True
        except OSError as exc:
            if exc.errno in (errno.EACCES, errno.EROFS, errno.EPERM):
                self.read_only = True
            return False

    def get(self, section: str, key: str, default: Any = None) -> Any:
        return self._config.get(section, {}).get(key, default)
