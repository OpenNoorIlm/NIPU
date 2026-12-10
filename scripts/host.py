import serial
import time
import random

PORT = '/dev/ttyUSB0'
BAUD = 115200

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.005) # Reduced from 20ms to 5ms for speed

def main():
    A = [[random.randint(-5, 5) for _ in range(4)] for _ in range(4)]
    B = [[random.randint(-5, 5) for _ in range(4)] for _ in range(4)]
    C = [[sum(A[i][k] * B[k][j] for k in range(4)) for j in range(4)] for i in range(4)]

    ser = serial.Serial(PORT, BAUD, timeout=3)
    ser.dtr = False
    ser.rts = False
    time.sleep(2)
    ser.reset_input_buffer()

    send_packet(ser, 0x80, 0x0000) # CONFIG

    for i in range(4):
        for j in range(4):
            send_packet(ser, i * 4 + j, A[i][j] & 0xFFFF)

    for i in range(4):
        for j in range(4):
            send_packet(ser, 0x20 + i * 4 + j, B[i][j] & 0xFFFF)

    print("Starting computation timer...")
    t_start = time.perf_counter() # START TIMER
    
    send_packet(ser, 0x40, 0x0000) # START
    
    # Read the 160 bytes response
    response = ser.read(160)
    
    t_end = time.perf_counter()   # STOP TIMER
    ser.close()

    # Calculate time
    elapsed_ms = (t_end - t_start) * 1000
    elapsed_us = elapsed_ms * 1000

    print(f"\n--- Timing ---")
    print(f"Total time (TX start byte + FPGA compute + UART TX of 160 bytes):")
    print(f"{elapsed_ms:.2f} ms ({elapsed_us:.0f} us)")

    # (The parsing and checking logic remains the same)
    text = response.decode('ascii', errors='ignore')
    valid_lines = [line for line in text.strip().split('\r\n') if len(line) == 8]
    
    errors = 0
    for i in range(4):
        for j in range(4):
            idx = i * 4 + j
            hw_val = int(valid_lines[idx], 16)
            if hw_val >= 0x80000000: hw_val -= 0x100000000
            if hw_val != C[i][j]: errors += 1

    if errors == 0:
        print("\n*** TEST PASSED! Hardware math is PERFECT! ***")
    else:
        print(f"\n*** TEST FAILED! ***")

if __name__ == '__main__':
    main()