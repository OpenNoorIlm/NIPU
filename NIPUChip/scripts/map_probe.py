#!/usr/bin/env python3
"""Address-tagged DDR3 mapping probe.

Writes value i to address i (i = 0..31), then reads 32 words back.
If the design's address mapping is identity, read[j] == j.
A constant shift j -> j+k reveals a fixed pipeline skew; random values
reveal a broken read-data alignment.
"""
import serial, time, sys

PORT = sys.argv[1] if len(sys.argv) > 1 else '/dev/ttyUSB0'


def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.02)


def read_words(ser, addr, count=32):
    ser.write(bytes([0xAA]))
    req_addr = 0x00020000 | addr
    ser.write(req_addr.to_bytes(4, 'big'))
    ser.write(b'\x00\x00')
    words = []
    start_time = time.time()
    while len(words) < count and (time.time() - start_time) < 4.0:
        line = ser.readline().decode('ascii', errors='ignore').strip()
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            words.append(int(line, 16))
    return words


def main():
    ser = serial.Serial(PORT, 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    time.sleep(4); ser.reset_input_buffer()

    n = 32
    print(f"Writing addr i <- 0x(i) for i=0..{n-1}")
    for i in range(n):
        send_packet(ser, i, i)
    time.sleep(0.2)

    # flush any late echo, then read
    ser.reset_input_buffer()
    words = read_words(ser, 0, n)
    ser.close()

    print("Read back:")
    for j, w in enumerate(words):
        src = f"addr {w}" if w < n else "garbage"
        match = "OK" if w == j else f"<- {src}"
        print(f"  read[{j:2d}] = 0x{w:04X}  {match}")

    got = {j: w for j, w in enumerate(words)}
    shifts = {w - j for j, w in got.items() if w < n}
    print(f"\nDetected shifts (source_addr - read_index): {sorted(shifts)}")


if __name__ == '__main__':
    main()
