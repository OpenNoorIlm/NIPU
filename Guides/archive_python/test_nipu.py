import serial
import time
import sys

PORT = input("Enter the ESP32 port (e.g., /dev/ttyUSB1): ")
BAUD = 115200

try:
    ser = serial.Serial()
    ser.port = PORT
    ser.baudrate = BAUD
    ser.timeout = 2
    ser.dtr = False  # CRITICAL: Prevents ESP32 from rebooting
    ser.rts = False
    
    ser.open()
    print("Waiting 3 seconds for ESP32...")
    time.sleep(3) 
    ser.reset_input_buffer()

    print("Sending Sync (0xAA)...")
    ser.write(b'\xAA')
    time.sleep(0.05)

    # 64 bytes of data (Little-Endian)
    data = bytearray()
    for i in range(32):
        data.append(i)       # Low byte
        data.append(0)       # High byte

    print(f"Sending 64 data bytes...")
    ser.write(data)
    
    print("Waiting for calculation and TX response...")
    time.sleep(1.0) 

    response = ser.read(ser.in_waiting)
    
    print("\n--- FPGA Response ---")
    print(response.decode('ascii', errors='replace'))
    print("---------------------\n")
    
    ser.close()

except Exception as e:
    print(f"Error: {e}")
