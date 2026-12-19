#!/usr/bin/env python3
"""Measure NIPU speed, retrying through USB/board flakiness.

The CP2102 and the FPGA wedge every now and then. This script keeps trying
(connect, run) and reflashes the FPGA when a run fails, so a benchmark can
finish unattended.

Usage: python3 scripts/nipu_speed.py [n_runs]
"""
import subprocess
import sys
import time

import numpy as np

from benchmark_nipu import Nipu

PORT = "/dev/ttyUSB0"
FLASH = "/home/bismillah/Projects/NIPU/NIPUChip/NIPU_FPGA/impl/pnr/NIPU_FPGA.fs"


def reflash():
    for _ in range(5):
        r = subprocess.run(["openFPGALoader", "-c", "ft232", FLASH],
                           capture_output=True, text=True, timeout=300)
        if "DONE" in r.stdout:
            return True
        time.sleep(2)
    return False


def connect(tries=8):
    for k in range(tries):
        try:
            return Nipu(PORT)
        except (SystemExit, Exception) as e:      # noqa: BLE001 - retry on anything
            print(f"  connect failed ({type(e).__name__}: {e}), retry {k + 1}/{tries}", flush=True)
            time.sleep(2)
    return None


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    A = np.eye(4, dtype=np.int64)
    B = np.arange(1, 17).reshape(4, 4)
    a_flat = [int(v) & 0xFFFF for v in A.flatten()]
    b_flat = [int(v) & 0xFFFF for v in B.flatten()]

    times = []
    nipu = connect()
    while len(times) < n:
        if nipu is None:
            print("  no board; reflashing", flush=True)
            reflash()
            nipu = connect()
            continue
        try:
            t0 = time.perf_counter()
            c = nipu.run(0x0000, a_flat, b_flat)
            dt = time.perf_counter() - t0
            if len(c) < 32:
                raise RuntimeError("short read")
            times.append(dt)
            print(f"  run {len(times)}/{n}: {dt * 1e3:.1f} ms", flush=True)
        except Exception as e:                   # noqa: BLE001 - retry on anything
            print(f"  run failed ({type(e).__name__}: {e}); reflashing", flush=True)
            try:
                nipu.ser.close()
            except Exception:
                pass
            nipu = None

    mean = sum(times) / len(times)
    print(f"\nNIPU one 4x4 product: mean {mean * 1e3:.1f} ms "
          f"(min {min(times) * 1e3:.1f}, max {max(times) * 1e3:.1f})", flush=True)
    print(f"  -> {64 / mean:.0f} MAC/s end-to-end", flush=True)


if __name__ == "__main__":
    main()
