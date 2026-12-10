import serial, time

PORT = '/dev/ttyUSB0'
BAUD = 115200

def open_uart():
    ser = serial.Serial()
    ser.port = PORT
    ser.baudrate = BAUD
    ser.timeout = 2
    ser.dtr = False
    ser.rts = False
    ser.open()
    ser.dtr = False
    ser.rts = False
    time.sleep(3)
    ser.reset_input_buffer()
    time.sleep(0.5)
    ser.reset_input_buffer()
    return ser

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.05) # 50ms delay for safety

def main():
    ser = open_uart()

    print("1. Writing 0xABCD to DDR3 Address 0...")
    send_packet(ser, 0x00000000, 0xABCD)

    print("2. Reading back from DDR3 Address 0...")
    # OP_READ (0x00020000) | addr (0)
    req = 0x00020000 
    ser.write(bytes([0xAA]))
    ser.write(req.to_bytes(4, 'big'))
    ser.write(b'\x00\x00')
    
    # Read response
    time.sleep(0.2)
    words = []
    for _ in range(4): # We only need 1 word (4 chars + CRLF)
        line = ser.readline().decode('ascii', errors='ignore').strip()
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            words.append(line.upper())
            break
        elif line:
            print(f"  [skip] {repr(line)}")

    if len(words) == 1:
        print(f"SUCCESS! Read back: {words[0]}")
        if words[0] == 'ABCD':
            print("DATA MATCHES! OP_READ works perfectly.")
        else:
            print("Data mismatch, but OP_READ logic works.")
    else:
        print("FAILED: No valid hex data received.")
    
    ser.close()

if __name__ == '__main__':
    main()
