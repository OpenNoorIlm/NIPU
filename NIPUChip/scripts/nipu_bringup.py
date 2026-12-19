#!/usr/bin/env python3
"""Flash NIPU and self-test until a good configuration is loaded.

SRAM loads over the flaky JTAG link are not always intact, and a corrupted
configuration shows up as data-dependent, wandering errors. This script
flashes, runs the known-good sweep and repeats until it passes.

Usage: python3 scripts/nipu_bringup.py [attempts]
"""
import subprocess
import sys
import time

import numpy as np

from benchmark_nipu import Nipu

PORT = "/dev/ttyUSB0"
FLASH = "/home/bismillah/Projects/NIPU/NIPUChip/NIPU_FPGA/impl/pnr/NIPU_FPGA.fs"


def flash():
    for _ in range(6):
        r = subprocess.run(["openFPGALoader", "-c", "ft232", FLASH],
                           capture_output=True, text=True, timeout=300)
        if "DONE" in r.stdout:
            return True
        time.sleep(2)
    return False


def sweep(nipu):
    """Known-good check: returns mismatches, or -1 if the board failed."""
    def w2m(c):
        raw = []
        for i in range(16):
            v = (c[2 * i + 1] << 16) | c[2 * i]
            raw.append(v - (1 << 32) if v & 0x80000000 else v)
        return np.array(raw).reshape(4, 4)
    B = np.zeros((4, 4), dtype=np.int64); B[0] = [1, 2, 3, 4]
    bad = 0
    for val in [-1, -2, -3, -4, -5, -8, -16, -30, 2, 30]:
        A = np.zeros((4, 4), dtype=np.int64); A[0, 0] = val
        try:
            got = w2m(nipu.run(0x0000, [int(v) & 0xFFFF for v in A.flatten()],
                                       [int(v) & 0xFFFF for v in B.flatten()]))[0]
        except Exception:
            return -1
        bad += (not np.array_equal(got, val * np.array([1, 2, 3, 4])))
    return bad


def main():
    attempts = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    for k in range(attempts):
        if not flash():
            print(f"attempt {k}: flash failed", flush=True)
            continue
        time.sleep(1)
        try:
            nipu = Nipu(PORT)
        except Exception as e:
            print(f"attempt {k}: connect failed ({e})", flush=True)
            continue
        bad = sweep(nipu)
        try:
            nipu.ser.close()
        except Exception:
            pass
        print(f"attempt {k}: sweep bad = {bad}", flush=True)
        if bad == 0:
            print("GOOD configuration loaded", flush=True)
            return
    print("no good configuration found", flush=True)


if __name__ == "__main__":
    main()
