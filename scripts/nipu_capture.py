#!/usr/bin/env python3
"""Dump NIPU's on-chip debug capture around a (possibly lost) run.

The 512-entry circular buffer records every change of
{ddr3_rd, data_ready, mem_busy, dma_state[3:0], rstate[2:0]}.
Readable at 0x3C00..0x3DFF (16 block reads); the write pointer is probe word 9.

Usage: python3 scripts/nipu_capture.py [port]
"""
import sys
import time

import numpy as np

from benchmark_nipu import Nipu

DMA = "IDLE READ_REQ READ_WAIT READ_CAPT LOAD_NET MAC_START MAC_WAIT WRITE_REQ DONE".split()
RD = "R_IDLE R_WAIT_IDLE R_WAIT_BUSY R_WAIT_DATA R_CAPTURE R_TX_SETUP R_TX_WAIT R_TX_NEXT".split()


def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
    nipu = Nipu(port)

    def onehot(val):
        A = np.zeros((4, 4), dtype=np.int64); A[0, 0] = val
        B = np.zeros((4, 4), dtype=np.int64); B[0] = [1, 2, 3, 4]
        c = nipu.run(0x0000, [int(v) & 0xFFFF for v in A.flatten()],
                              [int(v) & 0xFFFF for v in B.flatten()])
        raw = []
        for i in range(16):
            v = (c[2 * i + 1] << 16) | c[2 * i]
            raw.append(v - (1 << 32) if v & 0x80000000 else v)
        return np.array(raw).reshape(4, 4)[0]

    print("run a=-2:", onehot(-2).tolist())
    print("run a=-1:", onehot(-1).tolist(), "(want [-1, -2, -3, -4])")

    probe = nipu.read_block(0x3FFE, 32)
    wr = probe[9] & 0x1FF
    print(f"capture write pointer: {wr}")

    entries = []
    for blk in range(16):
        entries += nipu.read_block(0x3C00 + 32 * blk, 32)
    entries = [e & 0x3FF for e in entries]
    ordered = entries[wr:] + entries[:wr]          # oldest -> newest

    print("rd dr busy dma        rstate")
    for e in ordered[-70:]:
        rd, dr, busy = (e >> 9) & 1, (e >> 8) & 1, (e >> 7) & 1
        dma, rs = DMA[(e >> 3) & 0xF], RD[e & 7]
        print(f" {rd}  {dr}  {busy}   {dma:9s} {rs}")
    nipu.ser.close()


if __name__ == "__main__":
    main()
