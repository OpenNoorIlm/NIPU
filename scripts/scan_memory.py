import serial, time

def send_packet(ser, addr, data):
    ser.write(bytes([0xAA]))
    ser.write(addr.to_bytes(4, 'big'))
    ser.write(data.to_bytes(2, 'big'))
    time.sleep(0.02)

def read_words(ser, addr, count=64):
    ser.write(bytes([0xAA]))
    req_addr = 0x00020000 | addr
    ser.write(req_addr.to_bytes(4, 'big'))
    ser.write(b'\x00\x00')
    words = []
    start_time = time.time()
    while len(words) < count and (time.time() - start_time) < 3.0:
        line = ser.readline().decode('ascii', errors='ignore').strip()
        if len(line) == 4 and all(c in '0123456789ABCDEFabcdef' for c in line):
            words.append(line.upper())
    return words

def main():
    ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=0.5)
    ser.dtr = False; ser.rts = False
    time.sleep(4); ser.reset_input_buffer()

    A = [1, 2, 3, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    B = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]

    print("Writing A and B to addresses 0 and 16...")
    for i in range(16):
        send_packet(ser, 0x00000000 + i, A[i])
    for i in range(16):
        send_packet(ser, 0x00000010 + i, B[i])
    
    print("Starting MAC...")
    for _ in range(5):
        send_packet(ser, 0x00010000, 0x0000) 
        time.sleep(0.05)
    time.sleep(0.2)

    print("Reading 64 words from address 0...")
    result = read_words(ser, 0x00000000, 64)
    
    print("--- FULL MEMORY DUMP ---")
    for i in range(16):
        row = result[i*4 : (i+1)*4]
        # Print address in hex and the 4 words
        print(f"Addr 0x{i*4:02X}: " + "  ".join(row))
    
    ser.close()

if __name__ == "__main__":
    main()
