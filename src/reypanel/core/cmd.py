# SPDX-License-Identifier: MIT
"""Safe subprocess utilities: strictly shell=False and LC_ALL=C for all CLI fallbacks."""

from __future__ import annotations

import asyncio
import os
import re
import shlex
import shutil
import subprocess
from typing import Sequence

_DESKTOP_FIELD_CODES = re.compile(r"%[fFuUdDnNickvm]")


def c_locale_env(extra: dict[str, str] | None = None) -> dict[str, str]:
    """Return a copy of the environment with C locale enforced for deterministic parsing."""
    env = os.environ.copy()
    env["LC_ALL"] = "C"
    env["LANG"] = "C"
    env["LANGUAGE"] = "C"
    if extra:
        env.update(extra)
    return env


def strip_ansi(text: str) -> str:
    return re.sub(r"\x1b\[[0-9;]*m", "", text)


def run_cmd(
    args: Sequence[str],
    timeout: float = 3.0,
    extra_env: dict[str, str] | None = None,
) -> tuple[int, str, str]:
    """Execute a command safely without a shell and with LC_ALL=C enforced."""
    if not args:
        return -1, "", "empty command"
    try:
        proc = subprocess.run(
            list(args),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            env=c_locale_env(extra_env),
            shell=False,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except Exception as exc:
        return -1, "", str(exc)


async def run_cmd_async(
    args: Sequence[str],
    timeout: float = 3.0,
    extra_env: dict[str, str] | None = None,
) -> tuple[int, str, str]:
    """Asynchronously execute a command safely without a shell and with LC_ALL=C enforced."""
    if not args:
        return -1, "", "empty command"
    try:
        proc = await asyncio.create_subprocess_exec(
            *args,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            env=c_locale_env(extra_env),
        )
        try:
            stdout_b, stderr_b = await asyncio.wait_for(proc.communicate(), timeout=timeout)
        except asyncio.TimeoutError:
            proc.kill()
            await proc.communicate()
            return -1, "", "timeout"
        return (
            proc.returncode if proc.returncode is not None else -1,
            stdout_b.decode("utf-8", errors="replace"),
            stderr_b.decode("utf-8", errors="replace"),
        )
    except Exception as exc:
        return -1, "", str(exc)


def spawn_detached(args: Sequence[str]) -> bool:
    """Spawn a detached process safely without a shell."""
    if not args:
        return False
    exe = args[0]
    if not os.path.isabs(exe) and shutil.which(exe) is None:
        return False
    try:
        subprocess.Popen(
            list(args),
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            stdin=subprocess.DEVNULL,
            shell=False,
        )
        return True
    except OSError:
        return False


def open_path_or_url(target: str) -> bool:
    """Safely open a file path or URL via xdg-open without shell interpolation."""
    if not target:
        return False
    return spawn_detached(["xdg-open", target])


def parse_desktop_exec(exec_line: str) -> list[str]:
    """Convert a Freedesktop .desktop Exec= string into a safe argv list."""
    cleaned = _DESKTOP_FIELD_CODES.sub("", exec_line).strip()
    if not cleaned:
        return []
    try:
        tokens = shlex.split(cleaned)
    except ValueError:
        return []
    # Strip leading env assignments if `env` is not explicitly invoked
    idx = 0
    while idx < len(tokens) and "=" in tokens[idx] and not tokens[idx].startswith(("/", ".")):
        idx += 1
    return tokens[idx:]


def launch_desktop_exec(exec_line: str) -> bool:
    """Launch a .desktop Exec= command safely with shell=False."""
    argv = parse_desktop_exec(exec_line)
    if not argv:
        return False
    return spawn_detached(argv)


def detect_preferred_binary(configured: str, candidates: Sequence[str]) -> list[str]:
    """Resolve user-configured command or first available binary in candidates."""
    if configured.strip():
        argv = parse_desktop_exec(configured)
        if argv and (os.path.isabs(argv[0]) or shutil.which(argv[0])):
            return argv
    for cand in candidates:
        parts = cand.split()
        if parts and shutil.which(parts[0]):
            return parts
    return []
