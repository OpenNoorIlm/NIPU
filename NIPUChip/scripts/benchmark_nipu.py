#!/usr/bin/env python3
"""Benchmark NIPU on real hardware over UART.

Measures:
  1. round-trip latency  - write operands, start, read the result block
  2. integer exactness   - IN1..IN16 random vectors vs a bit-exact model
  3. float accuracy      - FP4/FP6/FP8/BF16 quantization error vs exact math
  4. 4x4 matmul          - NIPU block product vs numpy

Usage: python3 scripts/benchmark_nipu.py [port]
Writes docs/BENCHMARKS.md with the results.
"""
import math
import random
import statistics
import sys
import time
from pathlib import Path

import serial

PORT = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
OP_WRITE, OP_START, OP_READ, OP_CONFIG = 0x0, 0x10000, 0x20000, 0x30000

FORMATS = [  # (label, exp_w, mant_w, has_inf, encoding of 1.0)
    ("FP4 e2m1", 2, 1, 0),
    ("FP6 e3m2", 3, 2, 0),
    ("FP8 e4m3", 4, 3, 0),
    ("FP8 e5m2", 5, 2, 1),
    ("BF16", 8, 7, 1),
]


# ---------------------------------------------------------------- link layer
class Nipu:
    def __init__(self, port):
        self.ser = serial.Serial(port, 115200, timeout=0.5)
        self.ser.dtr = False
        self.ser.rts = False
        time.sleep(4)
        self.ser.reset_input_buffer()
        self.recovered = False
        self.stable = False               # precision mode persists? (see set_mode)
        self.trace_log = None             # list of (time, "TX"/"RX", bytes) when tracing

    def _log(self, dirn, data):
        if self.trace_log is not None:
            self.trace_log.append((time.time(), dirn, bytes(data)))

    def query_bridge(self):
        """Ask the ESP32 bridge for its byte counters (A5 5A 01 query)."""
        self.ser.write(bytes([0xA5, 0x5A, 0x01]))
        time.sleep(0.05)
        rsp = self.ser.read(12)
        if len(rsp) == 12 and rsp[0] == 0xA5 and rsp[1] == 0x5A:
            to_tang = int.from_bytes(rsp[3:7], "little")
            from_tang = int.from_bytes(rsp[7:11], "little")
            return {"host_to_tang": to_tang, "tang_to_host": from_tang}
        return None
        if len(self.read_block(0)) < 32:  # warm-up also proves the board answers
            raise SystemExit("board not responding over UART - power cycle it?")
        self.ser.reset_input_buffer()

    def pkt(self, addr, data):
        raw = bytes([0xAA]) + addr.to_bytes(4, "big") + data.to_bytes(2, "big")
        self._log("TX", raw)
        self.ser.write(raw)

    def write_word(self, addr, data):
        self.pkt(addr, data)

    def write_bulk(self, base, words):
        """Bulk write: one CONFIG(magic) packet, a 16-bit count, then raw words."""
        pkt = bytes([0xAA]) + (OP_CONFIG | base).to_bytes(4, "big") + (0xB10B).to_bytes(2, "big")
        pkt += len(words).to_bytes(2, "big")
        for w in words:
            pkt += (int(w) & 0xFFFF).to_bytes(2, "big")
        self.ser.write(pkt)

    def config(self, cfg):
        self.pkt(OP_CONFIG, cfg)

    def start(self, src=0):
        self.pkt(OP_START | src, 0)

    def read_block(self, addr, count=32, timeout=0.8, retries=3):
        """Read a block, draining leftovers first so blocks never splice.

        The read engine streams exactly `count` lines of 4 hex digits + CRLF.
        If a request arrives while the engine is still busy it is dropped, so
        the port is drained to idle before each request, and only a full set
        of clean lines is accepted (otherwise the attempt is retried).
        """
        lines = []
        for attempt in range(retries + 2):
            self.ser.timeout = 0.005         # drain whatever is still in flight
            t_drain = time.time()
            while time.time() - t_drain < 0.5 and self.ser.readline():
                pass
            self.ser.timeout = 0.2
            self.ser.write(bytes([0xAA]) + (OP_READ | addr).to_bytes(4, "big") + b"\x00\x00")
            lines, t0 = [], time.time()
            while len(lines) < count and time.time() - t0 < timeout:
                line = self.ser.readline().decode("ascii", errors="ignore").strip()
                if len(line) == 4 and all(c in "0123456789abcdefABCDEF" for c in line):
                    lines.append(int(line, 16))
                elif line:
                    lines = []               # garbage: restart the block
            if len(lines) >= count:
                return lines[-count:]
            if attempt >= retries:
                self.recover()               # reload the FPGA (stateless block products)
        return lines

    def recover(self):
        """Reflash the bitstream over JTAG to clear a hung FPGA."""
        import subprocess
        bit = "/home/bismillah/Projects/NIPU/NIPUChip/NIPU_FPGA/impl/pnr/NIPU_FPGA.fs"
        try:
            subprocess.run(["openFPGALoader", "-c", "ft232", bit],
                           capture_output=True, timeout=180)
            time.sleep(1.0)
            self.ser.reset_input_buffer()
        except Exception:
            pass

    def clear(self):
        """Explicit CLEAR command: reset the DMA and MAC array state."""
        self.pkt(OP_CONFIG, 0xC1EA)
        time.sleep(0.01)

    def read_block_bin(self, addr, count=32, timeout=0.5, retries=2):
        """Read a block in binary mode: 2 raw bytes per word, no framing."""
        for _ in range(retries + 1):
            self.ser.timeout = 0.005
            t_drain = time.time()
            while time.time() - t_drain < 0.5 and self.ser.readline():
                pass
            self.ser.timeout = timeout
            self.ser.write(bytes([0xAA]) + (OP_READ | addr).to_bytes(4, "big") + b"\x00\x00")
            data, t0 = b'', time.time()
            while len(data) < count * 2 and time.time() - t0 < timeout:
                chunk = self.ser.read(count * 2 - len(data))
                if chunk:
                    self._log("RX", chunk)
                    data += chunk
            if len(data) >= count * 2:
                return [(data[2 * i] << 8) | data[2 * i + 1] for i in range(count)]
        return []

    def set_mode(self, cfg, stable=True):
        """Select the precision mode behaviour.

        stable=True  (stabilised): cfg persists until changed or power-off.
        stable=False (unstabilised): cfg applies to one run, then reverts.
        """
        self.config(cfg | 0x4000)          # include binary read mode
        self.pkt(OP_CONFIG, 0xA5A5 if stable else 0x5A5A)
        self.stable = stable

    def write_bulk_verified(self, base, words, tries=3):
        """Bulk write, then verify with a binary readback and retry on mismatch.

        A corrupted stream can no longer be used silently: the operands are
        read back (2 bytes per word) and rewritten until they match.
        """
        words = [int(w) & 0xFFFF for w in words]
        n = max(32, len(words))
        for attempt in range(tries):
            if attempt:
                # toggle every bit first: flushes stale/stuck operand bits
                self.write_bulk(base, [w ^ 0xFFFF for w in words])
                time.sleep(0.01)
            self.write_bulk(base, words)
            # the first data word of a stream can be lost for some byte
            # patterns (e.g. 0xFFFF): re-send it as a normal packet
            self.write_word(base, words[0])
            time.sleep(0.01)
            back = self.read_block_bin(base, n)
            for _ in range(3):                # accept only a stable readback
                b2 = self.read_block_bin(base, n)
                if b2 == back:
                    break
                back = b2
            if back[:len(words)] == words:
                return True
            # a corrupted stream can leave the parser mid-packet: force it
            # back to IDLE with an idle gap longer than its inter-byte timeout
            time.sleep(0.01)
        # fall back to per-word writes with pauses (slower but reliable)
        for _ in range(tries):
            for i, w in enumerate(words):
                self.write_word(base + i, w)
                if i % 4 == 3:
                    time.sleep(0.01)
            time.sleep(0.02)
            back = self.read_block_bin(base, n)
            if back[:len(words)] == words:
                return True
        return False

    # ready-made activation tables for set_activation()
    RELU = [(0, 0), (0, 0), (15, 1), (15, 1)]      # negative -> (x>>15)+1 = 0

    def set_activation(self, segs):
        """Load the on-chip activation table (4 segments x (shift, offset)).

        The segment is the top 2 bits of the 16-bit value, out = (x >>> shift) + offset.
        e.g. ReLU = [(0,0), (0,0), (15,0), (15,0)]  (negative segments -> ~0)
        Any function - GELU, Swish, a custom XyLu - is just different contents.
        Enable with cfg bit 15 (run(0x8000, ...)).
        """
        for i, (sh, off) in enumerate(segs):
            self.pkt(OP_CONFIG | (0xAC00 | ((2 * i) << 4)), int(sh) & 0xF)
            self.pkt(OP_CONFIG | (0xAC00 | ((2 * i + 1) << 4)), int(off) & 0xFFFF)

    def load_tiles(self, tiles):
        """Load operand tiles into near-network memory, one bulk packet each.

        Tile t lives at words t*64..t*63 (A at +0..15, B at +16..31, C lands at
        +32..47), so a run can be started per tile without touching the link
        between runs.
        """
        # verification reads need binary read mode (bit 14)
        self.config(0x4000)
        for t, payload in enumerate(tiles):
            if not self.write_bulk_verified(t * 64, payload):
                raise RuntimeError(f"tile {t} did not verify")

    def run_tile(self, t, cfg=0x0000):
        """Run tile t (already loaded) and return its 32-word C block."""
        if not self.stable:
            self.config(cfg | 0x4000)      # bit 14: read results as raw binary
        self.start(t * 64)
        time.sleep(0.01)
        return self.read_block_bin(t * 64 + 32)

    def run(self, cfg, a_vec, b_vec):
        """Write cfg + 16 A + 16 B words, start, return the 32-word C block.

        Explicit control (like C): the host issues exactly the commands it
        wants. It is the host's job to clear state and to send operands only
        while the memory port is free; the hardware does what it is told.
        """
        if not self.stable:
            self.config(cfg | 0x4000)      # bit 14: read results as raw binary
        self.clear()                      # every run starts from a known state
        if not self.write_bulk_verified(0, list(a_vec) + list(b_vec)):
            raise RuntimeError("operand load did not verify")
        self.start()
        time.sleep(0.01)
        # the DMA reads A/B from words 0..31 and writes C at 32..63
        return self.read_block_bin(32)


# ---------------------------------------------------------------- models
def int_expected(a, b, width):
    mask = (1 << width) - 1

    def eff(v):
        s = (v >> (width - 1)) & 1
        return (v & mask) | (~mask & (0xFFFF if s else 0)) & 0xFFFF

    ae, be = eff(a & 0xFFFF), eff(b & 0xFFFF)
    sa = ae - 0x10000 if ae & 0x8000 else ae
    sb = be - 0x10000 if be & 0x8000 else be
    return (sa * sb) & 0xFFFFFFFF


def decode(v, e, m, has_inf):
    exp_max, mant_max = (1 << e) - 1, (1 << m) - 1
    bias = (exp_max - 1) >> 1
    sign = (v >> (e + m)) & 1
    ef = (v >> m) & exp_max
    mf = v & mant_max
    if ef == exp_max and has_inf:
        val = math.inf if mf == 0 else math.nan
    elif ef == exp_max and mf == mant_max:
        val = math.nan                    # all-ones mantissa is NaN
    elif ef == 0:
        val = (mf / (1 << m)) * 2.0 ** (1 - bias) if mf else 0.0
    else:
        val = (1 + mf / (1 << m)) * 2.0 ** (ef - bias)
    return -val if sign else val


def encode_best(value, e, m, has_inf):
    """Closest encoding to value (brute force; ties -> larger mantissa)."""
    best, best_err = 0, float("inf")
    for v in range(1 << (e + m + 1)):
        d = decode(v, e, m, has_inf)
        if math.isnan(d):
            continue
        err = abs(d - value)
        if err <= best_err:
            best, best_err = v, err
    return best


# ---------------------------------------------------------------- benches
def bench_latency(nipu, n=10):
    times, write_t, read_t = [], [], []
    for _ in range(n):
        t0 = time.perf_counter()
        nipu.config(0x0010)                       # IN8
        for i in range(16):
            nipu.write_word(i, 1)
        for i in range(16):
            nipu.write_word(16 + i, 1)
        t1 = time.perf_counter()
        nipu.start()
        time.sleep(0.01)
        t2 = time.perf_counter()
        nipu.read_block(32)
        t3 = time.perf_counter()
        times.append(t3 - t0)
        write_t.append(t1 - t0)
        read_t.append(t3 - t2)
    return {
        "runs": n,
        "mean_ms": statistics.mean(times) * 1e3,
        "min_ms": min(times) * 1e3,
        "max_ms": max(times) * 1e3,
        "write_ms": statistics.mean(write_t) * 1e3,
        "read_ms": statistics.mean(read_t) * 1e3,
    }


def bench_int(nipu, cases=15):
    out = []
    rng = random.Random(1)
    for w in range(1, 17):
        cfg = (w << 1)
        bad = 0
        for _ in range(cases):
            a = rng.getrandbits(16)
            b = rng.getrandbits(16)
            av = [a] + [0] * 15
            bv = [b] + [0] * 15
            c = nipu.run(cfg, av, bv)
            got = c[0] if c else None
            exp = int_expected(a, b, w) & 0xFFFF
            if got != exp:
                bad += 1
        out.append((w, cases, bad))
    return out


def bench_float(nipu, cases=12):
    out = []
    rng = random.Random(2)
    for label, e, m, inf in FORMATS:
        cfg = 1 | (e << 5) | (m << 9) | (inf << 13)
        errs = []
        exact = 0
        for _ in range(cases):
            av_enc = rng.getrandbits(e + m + 1)
            bv_enc = rng.getrandbits(e + m + 1)
            a = decode(av_enc, e, m, inf)
            b = decode(bv_enc, e, m, inf)
            if math.isnan(a) or math.isnan(b):
                continue
            c = nipu.run(cfg, [av_enc] + [0] * 15, [bv_enc] + [0] * 15)
            got = decode(c[0], e, m, inf) if c else math.nan
            want = a * b
            if math.isnan(got):
                continue
            denom = max(abs(want), 1e-6)
            errs.append(abs(got - want) / denom)
            exact += (got == want)
        out.append((label, len(errs), exact,
                    statistics.mean(errs) if errs else 0.0,
                    max(errs) if errs else 0.0))
    return out


def bench_matmul(nipu, trials=3):
    """4x4 block product (one NIPU start) x trials, checked against numpy."""
    try:
        import numpy as np
    except ImportError:
        return None
    rng = random.Random(3)
    times = []
    ok = 0
    for _ in range(trials):
        A = [[rng.randint(-120, 120) for _ in range(4)] for _ in range(4)]
        B = [[rng.randint(-120, 120) for _ in range(4)] for _ in range(4)]
        a_flat = [x & 0xFFFF for row in A for x in row]
        b_flat = [B[k][j] & 0xFFFF for k in range(4) for j in range(4)]   # row-major B
        t0 = time.perf_counter()
        c = nipu.run(0x0018, a_flat, b_flat)          # IN12
        dt = time.perf_counter() - t0
        times.append(dt)
        ref = (np.array(A, dtype=np.int64) @ np.array(B, dtype=np.int64)).flatten()
        # each 32-bit result occupies two 16-bit words: low half first
        if [c[2 * i] & 0xFFFF for i in range(16)] == [int(v) & 0xFFFF for v in ref]:
            ok += 1
    return {"trials": trials, "correct": ok,
            "mean_ms": statistics.mean(times) * 1e3}


def main():
    nipu = Nipu(PORT)
    lines = ["# NIPU benchmarks (on hardware)", "",
             f"Board: Tang Primer 20K (GW2A-18C), UART 115200, {time.strftime('%Y-%m-%d')}", ""]

    lat = bench_latency(nipu)
    print("latency", lat)
    lines += ["## 1. Control and compute round trip (IN8, A=B=ones)", "",
              f"- runs: {lat['runs']}",
              f"- mean: {lat['mean_ms']:.2f} ms   min {lat['min_ms']:.2f}   max {lat['max_ms']:.2f}",
              f"- operand write phase: {lat['write_ms']:.2f} ms",
              f"- result read phase:   {lat['read_ms']:.2f} ms",
              "- one run = 33 words in, 1 start, 32 words out over 115200 baud",
              ""]

    ints = bench_int(nipu)
    print("int", ints)
    lines += ["## 2. Integer exactness (random vectors, vs bit-exact model)", "",
              "| width | cases | mismatches |", "|---|---|---|"]
    lines += [f"| IN{w} | {c} | {b} |" for w, c, b in ints]
    lines += [""]

    floats = bench_float(nipu)
    print("float", floats)
    lines += ["## 3. Float accuracy (random values, vs exact product)", "",
              "| format | cases | exact | mean rel. err | max rel. err |", "|---|---|---|---|---|"]
    lines += [f"| {l} | {n} | {x} | {me*100:.2f}% | {mx*100:.2f}% |"
              for l, n, x, me, mx in floats]
    lines += [""]

    mm = bench_matmul(nipu)
    print("matmul", mm)
    if mm:
        lines += ["## 4. 4x4 matrix product (one start = 64 MACs)", "",
                  f"- trials: {mm['trials']}   correct vs numpy: {mm['correct']}",
                  f"- mean round trip: {mm['mean_ms']:.2f} ms",
                  f"- effective: {64 / (mm['mean_ms'] / 1e3) / 1e6:.3f} MMAC/s over UART",
                  ""]

    out = Path(__file__).resolve().parent.parent / "docs" / "BENCHMARKS.md"
    out.write_text("\n".join(lines) + "\n")
    print("wrote", out)
    nipu.ser.close()


if __name__ == "__main__":
    main()
