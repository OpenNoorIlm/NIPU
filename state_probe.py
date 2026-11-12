import serial, time
s = serial.Serial()
s.port = '/dev/ttyUSB1'
s.baudrate = 115200
s.timeout = 0.5
s.dtr = False
s.rts = False
s.open()

print("Waiting 5s for ESP32 boot...")
time.sleep(5)
s.reset_input_buffer()

print("\n[PHASE 1] Listen 2s — should see only 'I' (IDLE)")
t = time.time() + 2.0
while time.time() < t:
    if s.in_waiting:
        print(f"  {s.read(s.in_waiting)!r}")
        time.sleep(0.3)

print("\n[PHASE 2] Send 0xAA 0x11 0x20 0x00 0x00 (START)")
s.write(b'\xAA\x11\x20\x00\x00')

print("\n[PHASE 3] Listen 3s — state should evolve")
t = time.time() + 3.0
while time.time() < t:
    if s.in_waiting:
        print(f"  {s.read(s.in_waiting)!r}")
        time.sleep(0.3)

s.close()
