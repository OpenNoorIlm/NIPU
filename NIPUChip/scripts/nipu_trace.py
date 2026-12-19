#!/usr/bin/env python3
"""Byte-level trace of one NIPU run.

Prints every byte sent and received (with timestamps) plus the ESP32
bridge's byte counters before and after, so a lost byte on the link is
visible: the bridge's host->tang counter should equal the bytes we sent, and
the tang->host counter the bytes the FPGA transmitted.

Usage: python3 scripts/nipu_trace.py [port]
"""
import sys

import numpy as np

from benchmark_nipu import Nipu


def main():
    nipu = Nipu(sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0")
    before = nipu.query_bridge()
    print("bridge counters before:", before)

    A = np.eye(4, dtype=np.int64)
    B = np.arange(1, 17).reshape(4, 4)
    nipu.trace_log = []
    c = nipu.run(0x0000, [int(v) & 0xFFFF for v in A.flatten()],
                          [int(v) & 0xFFFF for v in B.flatten()])
    got = np.array([(c[2 * i + 1] << 16) | c[2 * i] for i in range(16)]).reshape(4, 4)
    print("result ok:", np.array_equal(got, A @ B))
    after = nipu.query_bridge()
    print("bridge counters after: ", after)
    if before and after:
        print(f"  delta host->tang {after['host_to_tang'] - before['host_to_tang']}, "
              f"tang->host {after['tang_to_host'] - before['tang_to_host']}")

    t0 = nipu.trace_log[0][0]
    for t, d, b in nipu.trace_log:
        print(f"{(t - t0) * 1e3:8.2f} ms {d} {len(b):4d}B {b.hex()}")
    nipu.ser.close()


if __name__ == "__main__":
    main()
