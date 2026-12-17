#!/usr/bin/env python3
"""IN1-IN16 and FP format sweep for NIPU over UART.

For each precision:
  1. OP_CONFIG sets the runtime cfg register.
  2. A = [x, 0, ...] and B = [y, 0, ...] are written to DDR3 (A at 0, B at 16).
  3. OP_START runs DMA -> BSRAM operands -> MAC -> DMA writes C at 32.
  4. 32 words are read back; C[0] (word 0) is checked.

Test vector: x = y = 1 (int) or 1.0 (float), so C[0] must be 1 / 1.0.

Usage: python3 scripts/test_formats.py [int|float|all] [port]

The design is split into two fitting bitstreams on the GW2A-18C:
  int   -> NIPU_FPGA/impl/pnr/NIPU_FPGA_int.fs    (IN1-IN16 sweep)
  float -> NIPU_FPGA/impl/pnr/NIPU_FPGA_float.fs  (FP4-BF16 sweep)
Flash the matching bitstream before running each mode.
"""
import serial, time, sys

MODE = sys.argv[1] if len(sys.argv) > 1 else 'all'
PORT = sys.argv[2] if len(sys.argv) > 2 else '/dev/ttyUSB0'
OP_WRITE, OP_START, OP_READ, OP_CONFIG = 0x0, 0x10000, 0x20000, 0x30000


def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]) + addr.to_bytes(4, 'big') + data.to_bytes(2, 'big'))
    time.sleep(0.005)


def read_words(ser, addr, count=32, timeout=3.0):
    ser.write(bytes([0xAA]) + (OP_READ | addr).to_bytes(4, 'big') + b'\x00\x00')
    words = []
    t0 = time.time()
    while len(words) < count and (time.time() - t0) < timeout:
        line = ser.readline().decode('ascii', errors='ignore').strip()
        # A status letter may still be in flight after boot and can be glued to
        # the first data word (e.g. "C0000"): keep the last 4 hex chars.
        if len(line) > 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            line = line[-4:]
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            words.append(int(line, 16))
    return words


def run_case(ser, label, cfg, x, y, expected):
    send_packet(ser, OP_CONFIG, cfg)
    for i in range(16):
        send_packet(ser, i, x if i == 0 else 0)
    for i in range(16):
        send_packet(ser, 16 + i, y if i == 0 else 0)
    send_packet(ser, OP_START, 0)
    time.sleep(0.05)                       # let the DMA/MAC finish
    words = read_words(ser, 32)
    time.sleep(0.05)                       # let the last TX word drain
    got = words[0] if words else None
    ok = (got == expected)
    print(f"  [{'PASS' if ok else 'FAIL'}] {label:10s} cfg=0x{cfg:04X}  C[0]=0x{got:04X}  expected 0x{expected:04X}"
          if got is not None else f"  [FAIL] {label:10s} cfg=0x{cfg:04X}  no data")
    return ok


def main():
    ser = serial.Serial(PORT, 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    time.sleep(4); ser.reset_input_buffer()

    # Warm-up read: the status-letter sender is only active until the first
    # read request, and a letter in flight can corrupt that first response.
    read_words(ser, 32)
    ser.reset_input_buffer()

    results = []

    if MODE in ('int', 'all'):
        print("=== Integer widths IN1-IN16 (A=B=1, expect C[0]=1) ===")
        for w in range(1, 17):
            cfg = (w << 1)          # cfg[0]=0 int, cfg[4:1]=width
            results.append(run_case(ser, f"IN{w}", cfg, 1, 1, 0x0001))

    if MODE in ('float', 'all'):
        print("\n=== Float formats (A=B=1.0, expect C[0]=1.0) ===")
        # (label, exp_w, mant_w, has_inf, encoding of 1.0)
        formats = [
            ("FP4 e2m1", 2, 1, 0, 0x2),
            ("FP6 e3m2", 3, 2, 0, 0x0C),
            ("FP8 e4m3", 4, 3, 0, 0x38),
            ("FP8 e5m2", 5, 2, 1, 0x3C),
            ("BF16",     8, 7, 1, 0x3F80),
        ]
        for label, e, m, inf, one in formats:
            cfg = 1 | (e << 5) | (m << 9) | (inf << 13)   # cfg[0]=1 float
            results.append(run_case(ser, label, cfg, one, one, one))

    ser.close()
    n_ok = sum(results)
    print(f"\n{n_ok}/{len(results)} passed")


if __name__ == '__main__':
    main()
