"""Hardware description and peak memory use, printed after inference.

Uses only the standard library and torch (no psutil), so it works in the
existing environment on Windows, Linux and macOS. Anything that cannot be
determined is reported as None and left out of the report.
"""

import os
import platform
import subprocess
import sys
from typing import Optional

import torch

GB = 1024 ** 3


def cpu_name() -> str:
    try:
        if sys.platform == 'win32':
            import winreg
            with winreg.OpenKey(
                winreg.HKEY_LOCAL_MACHINE,
                r'HARDWARE\DESCRIPTION\System\CentralProcessor\0',
            ) as key:
                return winreg.QueryValueEx(key, 'ProcessorNameString')[0].strip()
        if sys.platform == 'darwin':
            return subprocess.run(
                ['sysctl', '-n', 'machdep.cpu.brand_string'],
                capture_output=True, text=True, timeout=5,
            ).stdout.strip()
        with open('/proc/cpuinfo') as f:
            for line in f:
                if line.startswith('model name'):
                    return line.split(':', 1)[1].strip()
    except Exception:
        pass
    return platform.processor() or platform.machine()


def total_ram_bytes() -> Optional[int]:
    try:
        if sys.platform == 'win32':
            import ctypes

            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ('dwLength', ctypes.c_ulong),
                    ('dwMemoryLoad', ctypes.c_ulong),
                    ('ullTotalPhys', ctypes.c_ulonglong),
                    ('ullAvailPhys', ctypes.c_ulonglong),
                    ('ullTotalPageFile', ctypes.c_ulonglong),
                    ('ullAvailPageFile', ctypes.c_ulonglong),
                    ('ullTotalVirtual', ctypes.c_ulonglong),
                    ('ullAvailVirtual', ctypes.c_ulonglong),
                    ('ullAvailExtendedVirtual', ctypes.c_ulonglong),
                ]

            status = MEMORYSTATUSEX()
            status.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
            ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
            return status.ullTotalPhys
        return os.sysconf('SC_PAGE_SIZE') * os.sysconf('SC_PHYS_PAGES')
    except Exception:
        return None


def peak_process_ram_bytes() -> Optional[int]:
    """Peak resident memory of this (main) process so far."""
    try:
        if sys.platform == 'win32':
            import ctypes
            from ctypes import wintypes

            class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
                _fields_ = [
                    ('cb', wintypes.DWORD),
                    ('PageFaultCount', wintypes.DWORD),
                    ('PeakWorkingSetSize', ctypes.c_size_t),
                    ('WorkingSetSize', ctypes.c_size_t),
                    ('QuotaPeakPagedPoolUsage', ctypes.c_size_t),
                    ('QuotaPagedPoolUsage', ctypes.c_size_t),
                    ('QuotaPeakNonPagedPoolUsage', ctypes.c_size_t),
                    ('QuotaNonPagedPoolUsage', ctypes.c_size_t),
                    ('PagefileUsage', ctypes.c_size_t),
                    ('PeakPagefileUsage', ctypes.c_size_t),
                ]

            counters = PROCESS_MEMORY_COUNTERS()
            counters.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
            get_info = ctypes.windll.psapi.GetProcessMemoryInfo
            get_info.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
            handle = ctypes.windll.kernel32.GetCurrentProcess()
            if get_info(handle, ctypes.byref(counters), counters.cb):
                return counters.PeakWorkingSetSize
            return None
        import resource
        peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
        return peak if sys.platform == 'darwin' else peak * 1024  # macOS: bytes, Linux: KiB
    except Exception:
        return None


def gpu_driver_version() -> Optional[str]:
    try:
        out = subprocess.run(
            ['nvidia-smi', '--query-gpu=driver_version', '--format=csv,noheader'],
            capture_output=True, text=True, timeout=10,
        ).stdout.strip().splitlines()
        return out[0].strip() if out else None
    except Exception:
        return None


def os_name() -> str:
    if sys.platform == 'win32':
        version = platform.version()  # e.g. 10.0.26300
        try:
            build = int(version.split('.')[2])
        except (IndexError, ValueError):
            build = 0
        # Windows 11 still reports release "10"; it is build 22000 and later
        release = '11' if build >= 22000 else platform.release()
        return f'Windows {release} (build {version})'
    if sys.platform == 'darwin':
        return f'macOS {platform.mac_ver()[0]}'
    try:
        with open('/etc/os-release') as f:
            for line in f:
                if line.startswith('PRETTY_NAME='):
                    return line.split('=', 1)[1].strip().strip('"')
    except OSError:
        pass
    return f'{platform.system()} {platform.release()}'


def system_info() -> dict:
    """Static hardware / software description, as label -> text."""
    info = {
        'OS': os_name(),
        'CPU': f'{cpu_name()} ({os.cpu_count()} logical cores)',
    }
    ram = total_ram_bytes()
    if ram:
        info['RAM'] = f'{ram / GB:.1f} GB'
    if torch.cuda.is_available():
        idx = torch.cuda.current_device()
        props = torch.cuda.get_device_properties(idx)
        info['GPU'] = (
            f'{props.name} ({props.total_memory / GB:.1f} GB VRAM, '
            f'compute {props.major}.{props.minor})'
        )
        driver = gpu_driver_version()
        info['CUDA'] = f'{torch.version.cuda}' + (f' (driver {driver})' if driver else '')
    else:
        info['GPU'] = 'none (running on CPU)'
    info['Python / PyTorch'] = f'{platform.python_version()} / {torch.__version__}'
    return info


def reset_peak_memory():
    if torch.cuda.is_available():
        torch.cuda.reset_peak_memory_stats()


def peak_memory() -> dict:
    """Peak memory use since the last reset_peak_memory(), as label -> text."""
    usage = {}
    ram = peak_process_ram_bytes()
    if ram:
        usage['RAM (main process)'] = f'{ram / GB:.2f} GB'
    if torch.cuda.is_available():
        usage['VRAM used by tensors'] = f'{torch.cuda.max_memory_allocated() / GB:.2f} GB'
        usage['VRAM reserved by PyTorch'] = f'{torch.cuda.max_memory_reserved() / GB:.2f} GB'
    return usage
