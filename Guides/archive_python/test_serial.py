import serial
import time
import threading
import sys

# Hardcode the verified ESP32 port
PORT = '/dev/ttyUSB1'
BAUD = 115200

print(f"Connecting to {PORT} at {BAUD} baud...")
try:
    ser = serial.Serial(PORT, BAUD, timeout=0.1)
except Exception as e:
    print(f"FAILED to open {PORT}: {e}")
    sys.exit(1)

def read_thread():
    while True:
        try:
            if ser.in_waiting > 0:
                data = ser.read(ser.in_waiting)
                # Print as Hex and ASCII (ignoring non-printable chars)
                hex_str = data.hex()
                ascii_str = data.decode('ascii', errors='replace').replace('\r', '\\r').replace('\n', '\\n')
                print(f"[RX] HEX: {hex_str} | ASCII: {ascii_str}")
        except Exception as e:
            break

# Start background thread to read forever
t = threading.Thread(target=read_thread, daemon=True)
t.start()

print("=====================================================")
print("MONITOR STARTED. Press Ctrl+C to stop.")
print("If you don't see ESP32 boot text, press the RESET (EN) button on the ESP32 board.")
print("Spamming 0xAA + 64 bytes of data every 2 seconds...")
print("=====================================================")

try:
    while True:
        # Send test packet every 2 seconds
        time.sleep(2)
        print("\n--> [TX] Sending 0xAA Sync + 64 bytes of 0x31 ('1')")
        ser.write(b'\xAA' + b'\x31' * 64)
except KeyboardInterrupt:
    print("\nStopping monitor...")
    ser.close()