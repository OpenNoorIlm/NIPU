import serial, time

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.02)

def read_words(ser, addr, count=8):
    ser.write(bytes([0xAA]))
    req_addr = 0x00020000 | addr
    ser.write(req_addr.to_bytes(4, 'big'))
    ser.write(b'\x00\x00')
    words = []
    start_time = time.time()
    while len(words) < count and (time.time() - start_time) < 2.0:
        line = ser.readline().decode('ascii', errors='ignore').strip()
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            words.append(line.upper())
    return words

def main():
    ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    time.sleep(4); ser.reset_input_buffer()

    print("Writing markers to addresses 0 to 3...")
    send_packet(ser, 0x00000000, 0xAAAA)
    send_packet(ser, 0x00000001, 0xBBBB)
    send_packet(ser, 0x00000002, 0xCCCC)
    send_packet(ser, 0x00000003, 0xDDDD)
    time.sleep(0.1)

    print("Reading addresses 0 to 7...")
    result = read_words(ser, 0x00000000, 8)
    print("Result:", result)
    
    ser.close()

if __name__ == "__main__":
    main()
