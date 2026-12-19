import serial, time

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.05)

def main():
    ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    print("Waiting 4s for ESP32 to finish booting...")
    time.sleep(4)
    ser.reset_input_buffer()

    A = [1, 2, 3, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    B = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]

    print("\n--- Writing A and B ---")
    for i in range(16):
        send_packet(ser, 0x00000000 + i, A[i])
    for i in range(16):
        send_packet(ser, 0x00000010 + i, B[i])
    
    print("Requesting Read...")
    ser.write(bytes([0xAA]))
    ser.write((0x00020000).to_bytes(4, 'big'))
    ser.write(b'\x00\x00')

    print("Listening for 2 seconds (printing raw bytes):")
    start_time = time.time()
    while time.time() - start_time < 2.0:
        data = ser.read(100)
        if data:
            hex_str = data.hex()
            asc_str = ''.join(chr(b) if 32 <= b < 127 else '.' for b in data)
            print(f"RX: {hex_str}  |  {asc_str}")

    ser.close()

if __name__ == "__main__":
    main()
