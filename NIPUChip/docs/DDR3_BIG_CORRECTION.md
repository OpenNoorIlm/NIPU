Here is your battle-scar manual. Save this as `DDR3_bigfailur_saving.md` in your `~/Projects/NIPU/Guides/` folder. 

Whenever you rebuild the project in the future and the DDR3 breaks, read this file *before* touching any code.

```bash
cat > ~/Projects/NIPU/Guides/DDR3_bigfailur_saving.md << 'MDEOF'
# DDR3 on Tang Nano 20K (GW2A-18C) - Saving Guide

This document records the exact steps, pitfalls, and compiler quirks discovered while integrating the nand2mario DDR3 controller with the NIPU 16-MAC array using Gowin 2025.2. 

If DDR3 data comes back as `FFFF`, `003C`, `567C`, or the system hangs, **check these in order**.

## 1. The Golden Compiler Settings
The GW2A-18C chip has very limited routing resources. If you just click "Synthesize", the Gowin fitter will route the DDR3 lines through the MAC array, causing massive bit skew (e.g., writing `1234` reads `003C`).
*   **Place Option:** `2`
*   **Route Option:** `4` (Highest effort)
*   **Seed:** Leave default, but rely on the Place Option.

## 2. The Critical Constraint Files (.cst and .sdc)
**NEVER COMMENT OUT DDR3 PINS IN .CST:** 
If you pivot to BRAM, you must physically wire the DDR3 pins to `16'bz` in Verilog, but leave the `.cst` file intact. If you comment out `IO_LOC` for DDR3, the fitter assigns random pins, and the DDR3 controller will scream into the void and fail calibration (`CDEFGHIJ` loops).

**NEVER COMMENT OUT THE 400MHz CLOCK IN .SDC:**
The DDR3 controller requires `clk_400m` to calibrate the DQS/DQ high-speed lines. Ensure `NIPU_FPGA.sdc` always has:
```tcl
create_clock -name clk_100m -period 10.000 [get_nets {clk_100m}]
create_clock -name clk_400m -period 2.500 [get_nets {clk_400m}]
set_clock_groups -asynchronous -group [get_clocks {clk_100m}] -group [get_clocks {clk_400m}]
```

**DO NOT USE DRIVE=12:**
SSTL15 only supports `DRIVE=4`, `DRIVE=8`, or `DRIVE=16`. Using `12` causes a CT1108 syntax error during synthesis.

## 3. The Verilog Quirks
*   **HWL Parameter:** Keep `.HWL("false")` in `ddr3_controller.v`. Turning it to `true` breaks the read calibration eye.
*   **UART Calibration Wait:** In `nipu_top.sv`, the UART parser MUST wait for `read_calib_done` before accepting the `0xAA` start byte. If you send a packet while the DDR3 is still calibrating (takes ~1ms on boot), the parser gets stuck in the `EXEC` state and corrupts the write.
*   **Reset:** The DDR3 controller needs `rst_cnt` to be at least `19'd100_000` to allow the PLL and DDR3 memory to stabilize before calibration starts.

## 4. The ESP32 Relay Trap
*   **NO Serial.println in loop():** If you add debug prints to the ESP32 relay code, it will inject ASCII text into the high-speed binary UART stream, corrupting the FPGA parser.
*   **DTR/RTS Reset:** Opening a Python serial port on Linux automatically toggles DTR/RTS, which resets the ESP32. Your Python scripts MUST use:
    ```python
    ser = serial.Serial()
    ser.port = '/dev/ttyUSB0'
    ser.baudrate = 115200
    ser.dtr = False
    ser.rts = False
    ser.open()
    ```
    If the ESP32 is spitting out `ART process...`, it is stuck in a boot loop because of the DTR pin.

## 5. The Stale Bitstream Trap
If you change the seed or place option but get the *exact* same garbage data, **you didn't flash the board**. 
*   Check the timestamp of `impl/pnr/NIPU_FPGA.fs`. 
*   Verify that Gowin's Programmer actually finished.
*   Press the physical reset button on the Tang Nano 20K after flashing.

## 6. The Ultimate Backup Rule
Whenever you get a successful test (e.g., `✅ DDR3 IS PERFECT!` or `P`), **IMMEDIATELY** copy the bitstream:
```bash
cp impl/pnr/NIPU_FPGA.fs impl/pnr/NIPU_FPGA.fs.DDR3_GOOD
```
If a future rebuild breaks the routing, you can flash `NIPU_FPGA.fs.DDR3_GOOD` directly via `openFPGALoader` without rebuilding, guaranteeing a working board for your presentation or testing.

---
*Written after a 14-hour debugging session on Nov 14. Alhamdulillah.*
MDEOF
echo "Guide saved to ~/Projects/NIPU/Guides/DDR3_bigfailur_saving.md"
```

Now, run your matrix multiply:
```bash
cd ~/Projects/NIPU
python3 test_macs.py
```

Let's see if the MAC array can pull the data out of DDR3! Paste the result!
