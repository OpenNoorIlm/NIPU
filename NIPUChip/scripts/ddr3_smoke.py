#!/usr/bin/env python3
"""
DDR3 memory smoke tester for the Tang Primer 20K (GW2A-LV18PG256C8/I7).

Hammers the DDR3 through the UART packet interface:
    WRITE:  [0xAA] [addr(4B)] [data(2B)]
    READ:   [0xAA] [0x00020000 | addr(4B)] [0x0000]
The board responds with each read word as 4 hex chars + CRLF.

Usage:
    python3 ddr3_smoke.py            # default port, run a soak
    python3 ddr3_smoke.py --port /dev/ttyUSB1
    python3 ddr3_smoke.py --pattern random --words 512
    python3 ddr3_smoke.py --pattern walk --verbose
"""
import argparse, random, serial, sys, time

PORT = '/dev/ttyUSB0'
BAUD = 115200

# ---------- UART helpers ----------

def open_uart(port, baud=BAUD):
    ser = serial.Serial()
    ser.port = port
    ser.baudrate = baud
    ser.timeout = 3
    ser.dtr = False
    ser.rts = False
    ser.open()
    ser.dtr = False
    ser.rts = False
    time.sleep(3)
    ser.reset_input_buffer()
    time.sleep(0.5)
    ser.reset_input_buffer()
    return ser

def write_word(ser, addr, data):
    """Send a DDR3 WRITE command (OP_WRITE = bits [17:16] = 00)."""
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))

def read_word(ser, addr):
    """Send a DDR3 READ command (OP_READ = bits [17:16] = 10).
    The clean_addr fix in nipu_top strips bits [17:16], so the actual
    DDR3 address used = addr (address must fit in bits [15:0] and [26:18])."""
    req = 0x00020000 | addr
    ser.write(bytes([0xAA]))
    ser.write(req.to_bytes(4, 'big'))
    ser.write(b'\x00\x00')

def read_back(ser, addr, retries=25):
    """Read back the value for `addr`; returns int or None."""
    read_word(ser, addr)
    for _ in range(retries):
        line = ser.readline().decode('ascii', errors='ignore').strip()
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            return int(line, 16)
        # Drain non-data lines (status chars 'T','P','F', etc.)
        elif line:
            pass  # skip status/progress chars
    return None

# ---------- Patterns ----------

def gen_pattern(kind, nwords, seed=0xC0FFEE):
    rng = random.Random(seed)
    words = []
    for _ in range(nwords):
        if kind == 'zero':
            w = 0x0000
        elif kind == 'ones':
            w = 0xFFFF
        elif kind == 'walk':
            bit = (_ % 16)
            w = (1 << bit) & 0xFFFF
        elif kind == 'walkinv':
            bit = (_ % 16)
            w = ((1 << bit) & 0xFFFF) ^ 0xFFFF
        elif kind == 'addr':
            w = (_ & 0xFFFF)
        elif kind == 'aa55':
            w = 0xAA55 if (_ % 2 == 0) else 0x55AA
        else:  # random
            w = rng.getrandbits(16)
        words.append(w)
    return words

# ---------- Main ----------

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--port', default=PORT)
    ap.add_argument('--words', type=int, default=512, help='number of addresses to test')
    ap.add_argument('--pattern', default='random',
                    choices=['zero','ones','walk','walkinv','addr','aa55','random'])
    ap.add_argument('--seed', type=int, default=0xC0FFEE)
    ap.add_argument('--verbose', action='store_true')
    a = ap.parse_args()

    print(f"Opening UART {a.port} ...")
    ser = open_uart(a.port)
    print(f"Running DDR3 smoke test: {a.words} words, pattern='{a.pattern}'")
    print("=" * 60)

    words = gen_pattern(a.pattern, a.words, a.seed)
    fails = 0
    mismatches = []

    # Phase 1: write all
    print(f"[1/2] Writing {a.words} words to DDR3 ...")
    for i, w in enumerate(words):
        write_word(ser, i, w)
        if i % 64 == 0:
            time.sleep(0.02)  # brief settling for long bursts

    # Phase 2: read back and verify
    print(f"[2/2] Reading back and verifying ...")
    for i, expected in enumerate(words):
        got = read_back(ser, i)
        if got is None:
            print(f"  FAIL addr={i:#06x}: no response")
            fails += 1
            mismatches.append((i, expected, None))
            continue
        if got != expected:
            print(f"  FAIL addr={i:#06x}: got {got:#06x} want {expected:#06x}")
            fails += 1
            mismatches.append((i, expected, got))
        elif a.verbose:
            print(f"  ok   addr={i:#06x}: {got:#06x}")

    # Summary
    ok = a.words - fails
    print("=" * 60)
    print(f"RESULT: {ok}/{a.words} words passed, {fails} failed")
    if fails == 0:
        print(f"PASS: DDR3 smoke test OK ({a.words} words, pattern '{a.pattern}')")
    else:
        print(f"FAIL: {fails} mismatches")
        # show first 10 mismatches
        for i, e, g in mismatches[:10]:
            print(f"   addr {i:#06x}: got {g:#06x if g is not None else 'None'} want {e:#06x}")
    ser.close()
    return 1 if fails else 0

if __name__ == '__main__':
    sys.exit(main())