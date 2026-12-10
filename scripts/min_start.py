import serial, time

ser = serial.Serial()
ser.port = '/dev/ttyUSB1'
ser.baudrate = 115200
ser.timeout = 2
ser.dtr = False
ser.rts = False
ser.open()

print("Waiting 3s for ESP32...")
time.sleep(3.0)
ser.reset_input_buffer()

print("Sending ONLY 0x1120 (START command)...")
ser.write(b'\xAA\x11\x20\x00\x00')
print("Sent. Waiting 2s for NIPU response...")
time.sleep(2.0)

data = ser.read(ser.in_waiting)
print(f"Got {len(data)} bytes")
print(f"HEX: {data.hex(' ')}")
print(f"ASCII: {data.decode('ascii', errors='replace')}")

ser.close()