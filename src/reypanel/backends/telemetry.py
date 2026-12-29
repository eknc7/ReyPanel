# SPDX-License-Identifier: MIT
"""System telemetry backend with dGPU RTD3 sleep protection, AMD/Intel/NVIDIA support, and zero ps subprocesses."""

from __future__ import annotations

import shutil
import time
from pathlib import Path
from typing import Any

import psutil

from reypanel.core.cmd import run_cmd_async

_PCI_DISPLAY_CLASSES = ("0x0300", "0x0302")  # VGA controller / 3D controller
_NVIDIA_VENDOR = "0x10de"
_AMD_VENDOR = "0x1002"
_INTEL_VENDOR = "0x8086"


def check_dgpu_runtime_status(pci_root: Path = Path("/sys/bus/pci/devices")) -> tuple[str | None, str]:
    """
    Inspect PCI display devices for discrete GPU vendor and power/runtime_status.
    Returns (vendor_id_or_None, runtime_status) without waking suspended GPUs.
    """
    if not pci_root.is_dir():
        return None, "unknown"
    found: list[tuple[str, str]] = []
    for dev in sorted(pci_root.iterdir()):
        try:
            cls = (dev / "class").read_text(encoding="utf-8").strip().lower()
            if not cls.startswith(_PCI_DISPLAY_CLASSES):
                continue
            vendor = (dev / "vendor").read_text(encoding="utf-8").strip().lower()
            status_file = dev / "power" / "runtime_status"
            status = status_file.read_text(encoding="utf-8").strip().lower() if status_file.exists() else "active"
            found.append((vendor, status))
        except OSError:
            continue
    # Prefer discrete GPU (NVIDIA or 3D controller) when multiple GPUs exist
    for vendor, status in found:
        if vendor == _NVIDIA_VENDOR:
            return vendor, status
    for vendor, status in found:
        if vendor == _AMD_VENDOR:
            return vendor, status
    if found:
        return found[0]
    return None, "unknown"


class TelemetryBackend:
    """In-memory delta telemetry collector; never wakes sleeping dGPUs and never spawns `ps`."""

    def __init__(self, pci_root: Path = Path("/sys/bus/pci/devices"), drm_root: Path = Path("/sys/class/drm")) -> None:
        self._pci_root = pci_root
        self._drm_root = drm_root
        self._prev: dict[str, float] = {}

    async def collect(self, include_gpu: bool = True) -> dict[str, Any]:
        now = time.time()
        dt = max(0.2, now - self._prev.get("ts", now - 1.0))

        # CPU delta from /proc/stat
        cpu_pct = 0.0
        idle, total = 0, 0
        try:
            parts = [int(x) for x in Path("/proc/stat").read_text(encoding="utf-8").splitlines()[0].split()[1:]]
            idle = parts[3] + (parts[4] if len(parts) > 4 else 0)
            total = sum(parts)
            d_total = total - int(self._prev.get("cpu_total", total))
            d_idle = idle - int(self._prev.get("cpu_idle", idle))
            if d_total > 0:
                cpu_pct = max(0.0, min(100.0, (1.0 - d_idle / d_total) * 100.0))
            else:
                cpu_pct = psutil.cpu_percent(interval=None)
        except Exception:
            cpu_pct = psutil.cpu_percent(interval=None)

        freq = psutil.cpu_freq()
        cpu_freq_ghz = round(freq.current / 1000.0, 2) if freq and freq.current else 0.0
        cpu_phys = psutil.cpu_count(logical=False) or 0
        cpu_log = psutil.cpu_count(logical=True) or 0

        cpu_temp = 0
        nvme_temp = 0
        try:
            temps = psutil.sensors_temperatures() or {}
            for key in ("k10temp", "coretemp", "zenpower", "thinkpad", "dell_smm", "asus-ec-sensors", "acpitz"):
                if key in temps and temps[key]:
                    for t in temps[key]:
                        if t.current and t.current > 0:
                            cpu_temp = round(t.current)
                            break
                    if cpu_temp > 0:
                        break
            if "nvme" in temps and temps["nvme"]:
                nvme_temp = round(temps["nvme"][0].current)
        except Exception:
            pass

        vm = psutil.virtual_memory()
        sw = psutil.swap_memory()

        dio = psutil.disk_io_counters()
        disk_r = dio.read_bytes if dio else 0
        disk_w = dio.write_bytes if dio else 0
        disk_read_mbs = 0.0
        disk_write_mbs = 0.0
        if "disk_r" in self._prev and disk_r >= self._prev["disk_r"]:
            disk_read_mbs = round((disk_r - self._prev["disk_r"]) / dt / (1024 * 1024), 1)
        if "disk_w" in self._prev and disk_w >= self._prev["disk_w"]:
            disk_write_mbs = round((disk_w - self._prev["disk_w"]) / dt / (1024 * 1024), 1)

        du = psutil.disk_usage("/")

        nio = psutil.net_io_counters()
        net_r = nio.bytes_recv if nio else 0
        net_s = nio.bytes_sent if nio else 0
        net_down_bps = (net_r - self._prev["net_r"]) / dt if ("net_r" in self._prev and net_r >= self._prev["net_r"]) else 0.0
        net_up_bps = (net_s - self._prev["net_s"]) / dt if ("net_s" in self._prev and net_s >= self._prev["net_s"]) else 0.0

        self._prev = {
            "ts": now,
            "cpu_idle": float(idle),
            "cpu_total": float(total),
            "disk_r": float(disk_r),
            "disk_w": float(disk_w),
            "net_r": float(net_r),
            "net_s": float(net_s),
        }

        gpu = await self._read_gpu() if include_gpu else self._empty_gpu()
        npu_avail, npu_pct, npu_name, npu_state = self._read_npu()
        procs = self._collect_top_processes()

        return {
            "cpu": round(cpu_pct),
            "cpuFreqGhz": cpu_freq_ghz,
            "cpuPhys": cpu_phys,
            "cpuLog": cpu_log,
            "cpuTemp": cpu_temp,
            "ram": round(vm.percent),
            "ramUsedGb": round((vm.total - vm.available) / (1024 ** 3), 1),
            "ramTotalGb": round(vm.total / (1024 ** 3), 1),
            "ramAvailGb": round(vm.available / (1024 ** 3), 1),
            "swapUsedGb": round(sw.used / (1024 ** 3), 1),
            **gpu,
            "npuAvailable": npu_avail,
            "npu": npu_pct,
            "npuName": npu_name,
            "npuState": npu_state,
            "diskMbs": round(disk_read_mbs + disk_write_mbs, 1),
            "diskReadMbs": disk_read_mbs,
            "diskWriteMbs": disk_write_mbs,
            "diskUsedGb": round(du.used / (1024 ** 3)),
            "diskTotalGb": round(du.total / (1024 ** 3)),
            "nvmeTemp": nvme_temp,
            "netMbs": round((net_down_bps + net_up_bps) / (1024 * 1024), 2),
            "netDownBps": net_down_bps,
            "netUpBps": net_up_bps,
            "netTotalDownBytes": net_r,
            "netTotalUpBytes": net_s,
            "uptimeSec": max(0, int(now - psutil.boot_time())),
            "procCount": len(psutil.pids()),
            "procs": procs,
        }

    def _empty_gpu(self, sleeping: bool = False, available: bool = False) -> dict[str, Any]:
        return {
            "gpuAvailable": available,
            "gpuSleeping": sleeping,
            "gpu": 0,
            "gpuTemp": 0,
            "gpuVramUsedGb": 0.0,
            "gpuVramTotalGb": 0.0,
            "gpuPowerW": 0.0,
            "gpuClockMhz": 0,
            "gpuName": "GPU",
        }

    async def _read_gpu(self) -> dict[str, Any]:
        vendor, status = check_dgpu_runtime_status(self._pci_root)
        # BATTERY PROTECTION: Never invoke nvidia-smi or probe a sleeping dGPU in RTD3 D3cold!
        if status == "suspended":
            return self._empty_gpu(sleeping=True, available=True)

        if vendor == _NVIDIA_VENDOR and shutil.which("nvidia-smi"):
            rc, out, _ = await run_cmd_async(
                [
                    "nvidia-smi",
                    "--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total,power.draw,clocks.gr,name",
                    "--format=csv,noheader,nounits",
                ],
                timeout=1.5,
            )
            if rc == 0 and out.strip():
                parts = [p.strip() for p in out.strip().splitlines()[0].split(",")]
                if len(parts) >= 6:
                    try:
                        return {
                            "gpuAvailable": True,
                            "gpuSleeping": False,
                            "gpu": int(float(parts[0])),
                            "gpuTemp": int(float(parts[1])),
                            "gpuVramUsedGb": round(float(parts[2]) / 1024.0, 2),
                            "gpuVramTotalGb": round(float(parts[3]) / 1024.0, 1),
                            "gpuPowerW": round(float(parts[4]), 1),
                            "gpuClockMhz": int(float(parts[5])),
                            "gpuName": parts[6] if len(parts) >= 7 else "NVIDIA GPU",
                        }
                    except ValueError:
                        pass

        # AMD / Intel sysfs reading (zero subprocesses, zero wake overhead)
        amd_info = self._read_drm_sysfs_gpu()
        if amd_info is not None:
            return amd_info

        return self._empty_gpu(sleeping=False, available=False)

    def _read_drm_sysfs_gpu(self) -> dict[str, Any] | None:
        if not self._drm_root.is_dir():
            return None
        for card in sorted(self._drm_root.glob("card[0-9]*")):
            dev = card / "device"
            busy_f = dev / "gpu_busy_percent"
            if not busy_f.exists():
                continue
            try:
                busy = int(busy_f.read_text(encoding="utf-8").strip())
                vram_u = int((dev / "mem_info_vram_used").read_text(encoding="utf-8").strip()) if (dev / "mem_info_vram_used").exists() else 0
                vram_t = int((dev / "mem_info_vram_total").read_text(encoding="utf-8").strip()) if (dev / "mem_info_vram_total").exists() else 0
                temp = 0
                power_w = 0.0
                for hw in (dev / "hwmon").glob("hwmon*") if (dev / "hwmon").is_dir() else []:
                    if (hw / "temp1_input").exists():
                        temp = round(int((hw / "temp1_input").read_text(encoding="utf-8").strip()) / 1000.0)
                    if (hw / "power1_average").exists():
                        power_w = round(int((hw / "power1_average").read_text(encoding="utf-8").strip()) / 1_000_000.0, 1)
                return {
                    "gpuAvailable": True,
                    "gpuSleeping": False,
                    "gpu": busy,
                    "gpuTemp": temp,
                    "gpuVramUsedGb": round(vram_u / (1024 ** 3), 2),
                    "gpuVramTotalGb": round(vram_t / (1024 ** 3), 1),
                    "gpuPowerW": power_w,
                    "gpuClockMhz": 0,
                    "gpuName": "AMD/DRM GPU",
                }
            except (OSError, ValueError):
                continue
        return None

    def _read_npu(self) -> tuple[bool, int, str, str]:
        """Detect Intel/AMD NPU accelerator nodes (/sys/class/accel/accel*) without waking dGPU."""
        accel_root = Path("/sys/class/accel")
        if not accel_root.is_dir():
            return False, 0, "", ""
        nodes = sorted(accel_root.glob("accel*"))
        if not nodes:
            return False, 0, "", ""
        dev = nodes[0] / "device"
        driver = ""
        uevent = dev / "uevent"
        if uevent.exists():
            try:
                for line in uevent.read_text(encoding="utf-8", errors="ignore").splitlines():
                    if line.startswith("DRIVER="):
                        driver = line.split("=", 1)[1].strip().lower()
                        break
            except OSError:
                pass
        if driver == "amdxdna":
            label = "AMD XDNA"
        elif driver in ("intel_vpu", "ivpu"):
            label = "Intel NPU"
        elif driver:
            label = driver.upper()
        else:
            label = "AI NPU"

        rt = "ready"
        rt_f = dev / "power" / "runtime_status"
        if rt_f.exists():
            try:
                rt = rt_f.read_text(encoding="utf-8").strip().lower() or "ready"
            except OSError:
                pass
        return True, 0, label, rt

    def _collect_top_processes(self) -> list[dict[str, Any]]:
        seen: dict[str, dict[str, Any]] = {}
        ignore_prefixes = ("kworker", "rcu_", "irq/", "migration", "ksoftirqd")
        for p in psutil.process_iter(attrs=["pid", "name", "cpu_percent", "memory_info"]):
            try:
                info = p.info
                name = str(info.get("name") or "").strip()
                if not name or name in ("systemd", "python3") or name.startswith(ignore_prefixes):
                    continue
                mem = info.get("memory_info")
                rss_mb = round((mem.rss / (1024 * 1024)), 1) if mem else 0.0
                if rss_mb <= 0.1:
                    continue
                cpu = round(float(info.get("cpu_percent") or 0.0), 1)
                if name in seen:
                    seen[name]["cpu"] = round(seen[name]["cpu"] + cpu, 1)
                    seen[name]["memMb"] = round(seen[name]["memMb"] + rss_mb, 1)
                else:
                    seen[name] = {"pid": int(info["pid"]), "name": name, "cpu": cpu, "memMb": rss_mb}
            except (psutil.NoSuchProcess, psutil.AccessDenied):
                continue
        procs = sorted(seen.values(), key=lambda x: (-x["memMb"], -x["cpu"]))
        return procs[:18]
