import serial
import time

PORT = '/dev/ttyUSB1' 
BAUD = 115200

ser = serial.Serial(PORT, BAUD, timeout=1)
ser.dtr = False; ser.rts = False
time.sleep(3) # Wait for ESP32
ser.reset_input_buffer()

print("Sending 1 byte: 'A' (0x41)")
ser.write(b'A')
time.sleep(0.5)

response = ser.read(ser.in_waiting)
print(f"Received: {response}")

if response == b'A':
    print("SUCCESS! Hardware loopback is perfect.")
else:
    print("FAILED. No loopback.")
ser.close()