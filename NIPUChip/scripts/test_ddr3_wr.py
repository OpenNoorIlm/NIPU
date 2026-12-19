import serial, time

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.05)

def main():
    ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    time.sleep(6) # Wait for ESP32
    ser.reset_input_buffer()

    print("Flushing ESP32 UART buffer...")
    send_packet(ser, 0x000000FF, 0x0000) # Dummy packet to flush parser
    time.sleep(0.1)
    ser.reset_input_buffer()

    print("Writing 0x1234 to addr 0, 0x5678 to addr 1...")
    send_packet(ser, 0x00000000, 0x1234)
    send_packet(ser, 0x00000001, 0x5678)

    print("Reading back...")
    ser.write(bytes([0xAA, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00]))
    
    time.sleep(0.5)
    data = ser.read(100)
    print("Raw output:", data)
    
    if b'1234' in data and b'5678' in data:
        print("✅ DDR3 IS PERFECT!")
    else:
        print("❌ Data still corrupted. Try re-running.")
        
    ser.close()

if __name__ == "__main__":
    main()
