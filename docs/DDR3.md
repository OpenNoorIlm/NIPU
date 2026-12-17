# NIPU DDR3 Memory Controller - Debugging & Integration Guide

This document records the exact hardware setup, software configurations, and debugging steps for getting the 1Gbit DDR3 SDRAM working on the Tang Primer 20K. 

If the DDR3 calibration is failing (stuck on 'W'), or if reads/writes are returning garbage, **check these steps in order**.

## 1. Hardware & Power (The Silent Killer)
*   **Power Supply:** The Tang Primer 20K requires a stable 5V @ 0.5A minimum. The FTDI chip's 5V pin is not enough for the DDR3's current spikes during calibration.
*   **The Cable:** We upgraded to a **3A 60W USB cable**. Do not use cheap charge-only cables.
*   **FTDI Seating:** The FTDI USB connector on the board must be perfectly seated. A loose connection causes `pollFlag: fffffffe` errors in openFPGALoader and prevents the PLL from locking.
*   **Programming:** `openFPGALoader` can get stuck. The workaround is to open the Gowin GUI Programmer, let it fail/reset the JTAG chain, and then immediately run `openFPGALoader` from the terminal.

## 2. The Gowin IP Core Disaster (Why we abandoned it)
The official Gowin DDR3 IP Customization GUI is fundamentally broken. It silently reverts settings and generates invalid constraints.
**Do not use the Gowin DDR3 IP Core.**
*   It reverts `DQ_WIDTH` to 1 (defaults to a 1-bit bus instead of 16-bit).
*   It places the negative differential pins (`_n`) into the `.cst` file, causing `CT1000` (multiple driver) errors.
*   It requires proprietary calibration logic that hangs indefinitely if the PLL phase shift is even slightly off.

## 3. The Open-Source Controller (`nand2mario`)
We replaced the Gowin IP with the open-source `ddr3_controller.v` from `nand2mario/ddr3-tang-primer-20k`.
*   It handles ZQ calibration, write leveling, and read calibration internally.
*   It uses Gowin's low-level `OSER8_MEM` and `DQS` primitives.
*   **Requirement:** It requires a `Gowin_rPLL` outputting **398.25 MHz** (memory) and **99.56 MHz** (system), with a **90-degree phase shift** (`PSDA_SEL = "0100"`).

## 4. The Critical Constraints (`.cst` and `.sdc`)
To get the `nand2mario` controller to calibrate, the following constraints are mandatory.

### A. The `.sdc` (Timing Constraints)
The `nand2mario` controller uses raw primitives, so we cannot use `create_generated_clock`. We must constrain the nets directly.
```tcl
create_clock -name clk_100m -period 10.000 [get_nets {clk_100m}]
create_clock -name clk_400m -period 2.500 [get_nets {clk_400m}]
set_clock_groups -asynchronous -group [get_clocks {clk_100m}] -group [get_clocks {clk_400m}]
```

### B. The `.cst` (Pin Assignments)
*   **Differential Pins:** Gowin expects you to define **both** the positive and negative pins in a differential pair, but if you use `SSTL15D`, it will throw a multiple-driver error. The correct syntax is to list the positive pin and the negative pin in a single `IO_LOC` for the positive pin:
    `IO_LOC "DDR3_CK" J1,J3;`
*   **Bank Voltage:** You must explicitly set `BANK_VCCIO=1.5` on every DDR3 pin.
*   **Data Pins:** Data pins (`DQ`) originally carried `VREF=INTERNAL`. The Gowin PnR used here **rejects** that attribute (`CT1108: Illegal port attribute value`), so it was removed; SSTL15 inputs still get an internal reference by default. If a future IDE version accepts it, it can be re-added.
*   **PLL Placement:** The `nand2mario` README explicitly states that the PLL must be placed on the **left side** of the FPGA for write leveling to pass step 2. This is done via:
    `INST "u_pll/rpll_inst" LOC = PLL_L[0];`

## 5. Clock Domain Crossing (CDC) in the DMA Engine
**Bug:** The UART RX/TX modules originally ran on the 27MHz board clock, but the DDR3 and DMA ran on the 100MHz system clock.
**Symptom:** The FPGA would read from DDR3, but the UART TX never fired because a 1-cycle pulse on 100MHz is invisible to a 27MHz clock.
**Fix:** The entire `uart_rx` and `uart_tx` logic must be compiled with `CLK_FREQ=100_000_000` and clocked by `clk_100m`.

## 6. The "Poor Man's Logic Analyzer"
Because the Gowin GAO GUI is buggy, we built a UART-based diagnostic state machine. It prints a single letter every 50ms representing the internal state:
*   `L`: PLL not locked.
*   `R`: Reset sequence not finished.
*   `0`-`9`: Write leveling step (stuck on `2` means the DQS clock isn't reaching the DDR3).
*   `A`-`V`: Read calibration step.
*   `P`: Calibration passed and DMA test succeeded.
*   `F`: Calibration passed but data mismatch.

## 7. Current Roadmap (Next Steps)
If you are getting `0 words` from the `OP_READ` command:
1.  **Power Issue:** The ESP32 might be resetting due to a brownout when the DDR3 burst reads begin. Power the FPGA and ESP32 from separate sources if possible.
2.  **Bus Arbitration:** Check `nipu_top.sv` to ensure the `uart_rd` signal is actually muxing the DDR3 bus correctly when `OP_READ` is received.
3.  **Python Script:** Ensure the Python script waits at least 4 seconds after opening the port (with DTR/RTS disabled) before sending data, to let the ESP32 boot and relay stabilize.

## 8. Read-Data Capture Alignment (the "random positions" bug)

**Symptom:** writing `i` to address `i` and reading it back returned values at
seemingly random positions (e.g. `FE7C 2E04 BE20 ...`), and writing the same
value everywhere never read it back. Address mapping and bit capture looked
scrambled.

**Root cause:** in `nipu_top.sv`'s read engine, `r_buffer[r_idx] <= ddr3_dout`
happened on `ddr3_data_ready`. But `data_ready` is only a *command-slot*
signal - it pulses 8 cycles after the READ command (see the cycle diagram in
`ddr3_controller.v`), while the DDR3 burst data arrives about 22 cycles later
(CL6 + SERDES). The FSM therefore sampled `dout` while the IDES8
deserializers were still shifting bits in - hence partial/scrambled words at
wrong-looking addresses.

**Fix (`nipu_top.sv`):** a new `R_CAPTURE` state waits 30 cycles after
`data_ready` (whole burst + margin) and then stores `ddr3_dout`. Each read is
fully serialized: issue → wait busy → wait data_ready → wait capture → next.

**Verification on hardware** (`scripts/map_probe.py`, which writes `i` to
address `i` for 0..31 and reports the detected shift):
```
Detected shifts (source_addr - read_index): [0]
```
and the original `scripts/map_ddr3.py` returns the written markers
(`AAAA BBBB CCCC DDDD`) exactly.

**Related controller split:** during the nextpnr bring-up, `ddr3_controller.v`
had its `DQS` primitive replaced with fabric `dqs_leaf` logic and its `DLL`
with constants. Those hard blocks are essential on real silicon, so:
*   `NIPU_FPGA/src/ddr3_controller.v` - hardware/Gowin flow, real `DQS` + `DLL`.
*   `NIPU_FPGA/src/ddr3_controller_nextpnr.v` - nextpnr variant (no `DQS`/`DLL`),
    used only with the open-source flow.

**Note on stale bitstreams:** if the board streams endless `F` characters,
it is running the `ddr3_test_top` self-test bitstream (a failed self-test),
not `nipu_top` - reflash the correct `.fs` before running the packet-based
mapping tests.
