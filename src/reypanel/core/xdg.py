# SPDX-License-Identifier: MIT
"""XDG Base Directory and xdg-user-dirs path resolution for ReyPanel."""

from __future__ import annotations

import os
import re
from dataclasses import dataclass
from pathlib import Path

APP_SLUG = "reypanel"


def _xdg_path(env_var: str, fallback_rel: str) -> Path:
    raw = os.environ.get(env_var, "").strip()
    if raw and os.path.isabs(raw):
        return Path(raw) / APP_SLUG
    return Path.home() / fallback_rel / APP_SLUG


@dataclass(frozen=True)
class XdgPaths:
    config_dir: Path
    data_dir: Path
    state_dir: Path
    cache_dir: Path
    runtime_dir: Path

    @property
    def config_file(self) -> Path:
        return self.config_dir / "config.toml"

    @property
    def colors_file(self) -> Path:
        return self.config_dir / "colors.toml"

    @property
    def state_file(self) -> Path:
        return self.state_dir / "state.json"

    @property
    def data_file(self) -> Path:
        return self.data_dir / "user_data.json"

    @property
    def log_file(self) -> Path:
        return self.state_dir / "reypanel.log"

    @property
    def weather_cache(self) -> Path:
        return self.cache_dir / "weather_cache.json"

    @property
    def lyrics_cache(self) -> Path:
        return self.cache_dir / "lyrics_cache.json"

    @property
    def track_durations_cache(self) -> Path:
        return self.cache_dir / "track_durations.json"

    @property
    def ipc_socket(self) -> Path:
        return self.runtime_dir / "reypanel.sock"

    def ensure_writable_dirs(self) -> None:
        """Create mutable runtime directories; never fail on read-only config_dir (e.g. Nix)."""
        for d in (self.data_dir, self.state_dir, self.cache_dir):
            try:
                d.mkdir(parents=True, exist_ok=True)
            except OSError:
                pass
        try:
            self.config_dir.mkdir(parents=True, exist_ok=True)
        except OSError:
            pass


def get_xdg_paths() -> XdgPaths:
    runtime_raw = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if runtime_raw and os.path.isabs(runtime_raw):
        runtime_dir = Path(runtime_raw)
    else:
        runtime_dir = Path(f"/tmp/reypanel-{os.getuid()}")
        try:
            runtime_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
        except OSError:
            pass

    return XdgPaths(
        config_dir=_xdg_path("XDG_CONFIG_HOME", ".config"),
        data_dir=_xdg_path("XDG_DATA_HOME", ".local/share"),
        state_dir=_xdg_path("XDG_STATE_HOME", ".local/state"),
        cache_dir=_xdg_path("XDG_CACHE_HOME", ".cache"),
        runtime_dir=runtime_dir,
    )


def get_user_dirs() -> dict[str, Path]:
    """Parse XDG user-dirs.dirs without hardcoding locale-specific folder names."""
    home = Path.home()
    defaults = {
        "DESKTOP": home / "Desktop",
        "DOWNLOAD": home / "Downloads",
        "DOCUMENTS": home / "Documents",
        "PICTURES": home / "Pictures",
        "MUSIC": home / "Music",
        "VIDEOS": home / "Videos",
    }

    cfg_base = Path(os.environ.get("XDG_CONFIG_HOME") or (home / ".config"))
    user_dirs_file = cfg_base / "user-dirs.dirs"
    if not user_dirs_file.is_file():
        return defaults

    pat = re.compile(r'^XDG_([A-Z]+)_DIR="([^"]+)"')
    try:
        for line in user_dirs_file.read_text(encoding="utf-8", errors="ignore").splitlines():
            m = pat.match(line.strip())
            if not m:
                continue
            key, val = m.group(1), m.group(2)
            if key in defaults:
                expanded = val.replace("$HOME", str(home))
                defaults[key] = Path(expanded)
    except OSError:
        pass
    return defaults
