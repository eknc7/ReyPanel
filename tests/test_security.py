# SPDX-License-Identifier: MIT
"""Security, injection resistance, read-only Nix config, and offline-first tests."""

from __future__ import annotations

import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from reypanel.core.cmd import launch_desktop_exec, open_path_or_url, parse_desktop_exec, run_cmd
from reypanel.core.config import ConfigManager, DEFAULT_CONFIG
from reypanel.core.xdg import get_xdg_paths


class TestSecurityAndHardening(unittest.TestCase):
    def test_shell_injection_blocked_in_open_path(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            pwn = Path(td) / "pwned.txt"
            malicious = f"foo'; touch {pwn}; echo 'bar"
            with mock.patch("reypanel.core.cmd.subprocess.Popen") as popen_mock:
                with mock.patch("reypanel.core.cmd.shutil.which", return_value="/usr/bin/xdg-open"):
                    ok = open_path_or_url(malicious)
            self.assertTrue(ok)
            popen_mock.assert_called_once()
            args, kwargs = popen_mock.call_args
            self.assertEqual(args[0], ["xdg-open", malicious])
            self.assertFalse(kwargs.get("shell", True))
            self.assertFalse(pwn.exists())

    def test_desktop_exec_parses_safely_without_shell(self) -> None:
        argv = parse_desktop_exec('FOO=1 /usr/bin/app --flag "hello world" %U')
        self.assertEqual(argv, ["/usr/bin/app", "--flag", "hello world"])

        with mock.patch("reypanel.core.cmd.subprocess.Popen") as popen_mock:
            ok = launch_desktop_exec("/usr/bin/true $(touch /tmp/should_not_run)")
        self.assertTrue(ok)
        _, kwargs = popen_mock.call_args
        self.assertFalse(kwargs.get("shell", True))

    def test_run_cmd_enforces_c_locale_and_no_shell(self) -> None:
        rc, out, _ = run_cmd(["python3", "-c", "import os; print(os.environ['LC_ALL'], os.environ['LANG'])"])
        self.assertEqual(rc, 0)
        self.assertEqual(out.strip(), "C C")

    def test_strict_offline_first_defaults(self) -> None:
        online = DEFAULT_CONFIG["online"]
        self.assertFalse(online["weather_enabled"])
        self.assertFalse(online["auto_ip_location"])
        self.assertFalse(online["lyrics_enabled"])
        self.assertFalse(online["lyrics_translation_enabled"])
        self.assertFalse(online["track_duration_lookup"])
        self.assertFalse(DEFAULT_CONFIG["notifications"]["act_as_daemon"])

    def test_read_only_xdg_config_never_crashes(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cfg_root = Path(td) / "cfg"
            app_dir = cfg_root / "reypanel"
            app_dir.mkdir(parents=True)
            cfg_file = app_dir / "config.toml"
            cfg_file.write_text("[general]\nlanguage = \"tr\"\n", encoding="utf-8")
            os.chmod(cfg_file, stat.S_IRUSR | stat.S_IRGRP | stat.S_IROTH)
            os.chmod(app_dir, stat.S_IRUSR | stat.S_IXUSR | stat.S_IRGRP | stat.S_IXGRP)

            try:
                env_override = {
                    "XDG_CONFIG_HOME": str(cfg_root),
                    "XDG_DATA_HOME": str(Path(td) / "data"),
                    "XDG_STATE_HOME": str(Path(td) / "state"),
                    "XDG_CACHE_HOME": str(Path(td) / "cache"),
                    "XDG_RUNTIME_DIR": str(Path(td) / "run"),
                }
                with mock.patch.dict(os.environ, env_override, clear=False):
                    paths = get_xdg_paths()
                    cm = ConfigManager(paths)
                    self.assertEqual(cm.get("general", "language"), "tr")
                    self.assertTrue(cm.read_only)
                    # Attempting to save must gracefully return False without raising EACCES/EROFS
                    saved = cm.set_value("general", "language", "en", persist=True)
                    self.assertFalse(saved)
            finally:
                os.chmod(app_dir, stat.S_IRWXU)
                os.chmod(cfg_file, stat.S_IRUSR | stat.S_IWUSR)

    def test_xdg_paths_respect_env_variables(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            env = {
                "XDG_CONFIG_HOME": f"{td}/c",
                "XDG_DATA_HOME": f"{td}/d",
                "XDG_STATE_HOME": f"{td}/s",
                "XDG_CACHE_HOME": f"{td}/k",
                "XDG_RUNTIME_DIR": f"{td}/r",
            }
            with mock.patch.dict(os.environ, env, clear=False):
                paths = get_xdg_paths()
                self.assertEqual(paths.config_file, Path(f"{td}/c/reypanel/config.toml"))
                self.assertEqual(paths.data_dir, Path(f"{td}/d/reypanel"))
                self.assertEqual(paths.state_dir, Path(f"{td}/s/reypanel"))
                self.assertEqual(paths.cache_dir, Path(f"{td}/k/reypanel"))
                self.assertEqual(paths.ipc_socket, Path(f"{td}/r/reypanel.sock"))


if __name__ == "__main__":
    unittest.main()
