#!/usr/bin/env python3
"""Dump NIPU's on-chip debug capture around a (possibly lost) run.

Two captures are readable over the debug window:
  state  0x3C00..0x3DFF  every change of
        {ddr3_rd, data_ready, mem_busy, dma_state[3:0], rstate[2:0]}
        (write pointer: probe word 9)
  data   0x3A00..0x3BFF  the data of every DMA operand read,
        0x3800..0x39FF  its word index (write pointer: probe word 10)

Usage: python3 scripts/nipu_capture.py [port]
"""
import sys

import numpy as np

from benchmark_nipu import Nipu

DMA = "IDLE READ_REQ READ_WAIT READ_CAPT LOAD_NET MAC_START MAC_WAIT WRITE_REQ DONE".split()
RD = "R_IDLE R_WAIT_IDLE R_WAIT_BUSY R_WAIT_DATA R_CAPTURE R_TX_SETUP R_TX_WAIT R_TX_NEXT".split()


def s16(v):
    return v - (1 << 16) if v & 0x8000 else v


def main():
    port = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
    nipu = Nipu(port)

    def onehot(val):
        A = np.zeros((4, 4), dtype=np.int64); A[0, 0] = val
        B = np.zeros((4, 4), dtype=np.int64); B[0] = [1, 2, 3, 4]
        payload = [int(v) & 0xFFFF for v in A.flatten()] + [int(v) & 0xFFFF for v in B.flatten()]
        c = nipu.run(0x0000, payload[:16], payload[16:])
        raw = []
        for i in range(16):
            v = (c[2 * i + 1] << 16) | c[2 * i]
            raw.append(v - (1 << 32) if v & 0x80000000 else v)
        return np.array(raw).reshape(4, 4)[0], payload

    print("run a=-2:", onehot(-2)[0].tolist())
    got, payload = onehot(-1)
    print("run a=-1:", got.tolist(), "(want [-1, -2, -3, -4])")

    probe = nipu.read_block(0x3FFE, 32)
    wr, dwr = probe[9] & 0x1FF, probe[10] & 0x1FF

    # ---- data capture: what the DMA actually read, word by word ----
    lo, hi = [], []
    for blk in range(16):
        lo += nipu.read_block(0x3A00 + 32 * blk, 32)
        hi += nipu.read_block(0x3800 + 32 * blk, 32)
    entries = [((hi[k] & 0x1FF) << 16) | (lo[k] & 0xFFFF) for k in range(512)]
    ordered = entries[dwr:] + entries[:dwr]
    print(f"\ndata capture ({dwr} entries), last 64 reads of the job:")
    print(" addr  read    expected")
    for e in ordered[-64:]:
        addr, val = (e >> 16) & 0x1FF, e & 0xFFFF
        exp = payload[addr] if addr < 32 else None
        mark = "" if exp is None or exp == val else "   <-- MISMATCH"
        print(f" {addr:4d}  {s16(val):7d} {s16(exp) if exp is not None else '-':>9}{mark}")

    # ---- state capture: handshake history ----
    st = []
    for blk in range(16):
        st += nipu.read_block(0x3C00 + 32 * blk, 32)
    st = [e & 0x3FF for e in st]
    ost = st[wr:] + st[:wr]
    print(f"\nstate capture ({wr} entries), last 24:")
    print("rd dr busy dma        rstate")
    for e in ost[-24:]:
        print(f" {(e>>9)&1}  {(e>>8)&1}  {(e>>7)&1}   {DMA[(e>>3)&0xF]:9s} {RD[e&7]}")
    nipu.ser.close()


if __name__ == "__main__":
    main()
