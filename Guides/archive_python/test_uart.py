import serial, time, sys

PORT = input("Enter the ESP32 port (e.g., /dev/ttyUSB1): ")
ser = serial.Serial(PORT, 115200, timeout=1)

print("Waiting 5s for ESP32 boot...")
time.sleep(5)
ser.reset_input_buffer()

print("Sending 0xAA + 64 bytes of data...")
ser.write(b'\xAA' + b'\x31' * 64)

time.sleep(1)
resp = ser.read(ser.in_waiting)

print(f"\n--- FPGA RESPONSE ---\n{resp.hex()}\n{resp.decode('ascii', errors='ignore')}\n---------------------")
if not resp:
    print("No response. Check the TX/RX wire swap again.")
ser.close()