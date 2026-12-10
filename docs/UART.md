# NIPU FPGA - UART Debugging & Hardware Guide

This document records the exact hardware setup, software configurations, and debugging steps for getting the NIPU FPGA to communicate over UART. 

If the FPGA is not sending math results, getting 0 bytes, or failing to program, **check these steps in order**.

## 1. The Architecture (How the hardware is connected)
*   **FPGA:** Gowin Tang Primer 20K (GW2A-18C).
*   **JTAG / Programming:** FTDI FT232H USB chip.
*   **UART / Serial Data:** ESP32 (CP210x USB bridge).
*   **Power:** The FPGA requires BOTH the FTDI and the ESP32 to be connected to provide enough power to the I/O banks. 
*   **Relay:** The ESP32 runs a bidirectional UART relay between the PC and the FPGA.

## 2. Physical Wiring (ESP32 to FPGA)
The wires MUST be crossed (TX goes to RX).
*   **ESP32 GPIO 25 (TX)** 👉 **FPGA T13 (UART RX)**
*   **ESP32 GPIO 26 (RX)** 👈 **FPGA M11 (UART TX)**
*   **GND** 👉 **GND** (Crucial: They must share a common ground).

## 3. Top-Level Module & `.cst` Constraint Mismatch (Error CT1135)
**Symptom:** Gowin Synthesize fails with `ERROR (CT1135): Can't find object named 'uart_rx_pin'`.
**Cause:** The `NIPU_FPGA.cst` file uses specific names for the physical pins. If `fpga_top.sv` uses different names, the pins float and UART dies.
**Fix:** The `.cst` file strictly requires these port names in `fpga_top.sv`:
```systemverilog
module fpga_top (
    input  logic clk,           // H11
    input  logic uart_rx_in,    // T13
    output logic uart_tx_out    // M11
);
```

## 4. The ESP32 Boot Loop (False Positives)
**Symptom:** Python reads 4000+ bytes of garbage like `[relay] ready...` repeatedly, or gets 0 bytes.
**Cause:** When Python opens the serial port, Linux automatically toggles the `DTR` and `RTS` pins, which are wired to the ESP32's EN/BOOT pins. This resets the ESP32 into a boot loop.
**Fix:** Always disable DTR/RTS in `scripts/host.py` right after opening the port:
```python
ser = serial.Serial('/dev/ttyUSB0', 115200, timeout=3)
ser.dtr = False
ser.rts = False
```

## 5. The Unidirectional Relay Trap
**Symptom:** FPGA can talk to PC, but PC cannot send commands to FPGA.
**Cause:** The ESP32 was flashed with `uart_relay.ino` instead of `esp32Talker.ino`. 
**Fix:** Ensure ESP32 is running this exact code:
```cpp
void setup() {
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, 26, 25); // RX=26, TX=25
}
void loop() {
    while (Serial2.available()) Serial.write(Serial2.read());   // FPGA -> PC
    while (Serial.available())  Serial2.write(Serial.read());   // PC -> FPGA
}
```

## 6. The JTAG Programming Nightmare (`ftdi_sio` conflict)
**Symptom:** `openFPGALoader` says `Error: no device found` or `unable to open ftdi device: -3`. Gowin GUI says `Gowin Device not found`.
**Cause:** The Linux kernel's `ftdi_sio` driver grabs the FT232H chip for serial communication, blocking the JTAG tools.
**Fix A (openFPGALoader):** Unbind the device from the kernel right before flashing:
```bash
for dev in $(ls /sys/bus/usb/drivers/ftdi_sio/ | grep ':'); do echo -n "$dev" | sudo tee /sys/bus/usb/drivers/ftdi_sio/unbind; done
sudo openFPGALoader -c ft232 -b tangprimer20k --freq 2000000 impl/pnr/NIPU_FPGA.fs
```
**Fix B (Gowin GUI):** In the Cable Setting window, **uncheck** `using ftd2xx driver` and use the `WINUSB` driver instead.

## 7. The Ultimate Sanity Check: The Echo Test
If you are getting 0 bytes and don't know if the hardware or the math logic is broken, isolate the hardware using the **Echo Test**.
1. Set `echo_top.sv` as the Top Module.
2. This bypasses the `collector` and the NIPU logic, directly wiring UART RX to UART TX.
3. If `b'HELLO'` echoes back, the wiring, pins, and UART cores are 100% perfect, and the bug is in the NIPU matrix logic.

## 8. Protocol Details
If the math is failing, check `scripts/host.py` packet formatting:
*   `0xAA` = Start Byte
*   `32-bit` Address
*   `16-bit` Data
*   Address `0x80` = CONFIG (Integer Mode)
*   Address `0x40` = START (Trigger computation)
