# NIPU hardware bring-up notes

Lessons from getting the MAC array to produce correct results on the
Tang Primer 20K (GW2A-18C). Each item was a real bug found on silicon.

## Results

| Build | Formats | Hardware result |
|-------|---------|-----------------|
| `NIPU_FPGA_int.fs` | IN1–IN16 | 16/16 pass |
| `NIPU_FPGA_float.fs` (FLOAT_ROWS=1) | FP4, FP6, FP8 e4m3, FP8 e5m2, BF16 | 5/5 pass |
| `NIPU_FPGA_both.fs` (USE_FLOAT+INT_EN, FLOAT_ROWS=1) | both, selected by `cfg[0]` | 21/21 pass |

Extra data checks on the int build: `3*5=15`, `7*9=63` (IN8),
`0x1234*1=0x0234` (IN12, bit 11 is 0 so it is positive), `-2*3=-6`.

## Debugging method

The board has no logic analyzer connection, so the design
self-instruments:

- The UART read path can return internal signals for a special address
  (see "Debug probe" below), so a Python script can read out what a
  register holds after a run.
- A marker value written to the result address before a run shows
  whether the DMA's write-back stage was reached at all.
- Each hypothesis was first reproduced in a Questa testbench of the
  exact hardware path (DMA + BSRAM model + network), then fixed in RTL
  and confirmed on the board.

## 1. Hybrid memory map

The DDR3 read capture in `nipu_top` is placement-marginal, so low
addresses (< 32K words) are served by the on-chip BSRAM (`bram_ctrl`)
and only higher addresses go to DDR3. Format tests therefore do not
depend on DDR3 calibration.

## 2. DDR3 capture alignment

`data_ready` marks the command pipeline slot, not the arrived data. The
DDR3 burst lands roughly 22 cycles later, so the DMA and read engine
wait 30 cycles after `data_ready` before sampling `dout`.

## 3. `logic x = expr;` is NOT a continuous assignment

`mac.sv` had:

```systemverilog
logic [4:0] int_width = {1'b0, cfg[4:1]};
```

That is a one-time variable initialization. Simulation only worked
because `cfg` happened to have its default value at time 0; on the FPGA
the register powers up as 0, so `mask = 0` and every MAC result was 0.
Gowin synthesis warned `EX3780: Using initial value of 'int_width'
since it is never assigned`. Use `wire` (or `assign`) for anything that
must follow an input:

```systemverilog
wire [4:0] int_width = {1'b0, cfg[4:1]};
```

## 4. MAC datapath timing

At 100 MHz the float MAC path (`cfg -> decode -> multiply -> normalize ->
round -> acc`) is ~72 ns over 64 logic levels; the 100 MHz domain had
1282 setup violations and an actual Fmax of 13.9 MHz. Instead of slowing
the whole design (which would break DDR3 and UART timing), the MAC
datapath advances on a clock enable (`ce`) once every 16 cycles
(6.25 MHz effective). All interfaces stay at 100 MHz:

- `compressor4` and `mac` take `ce` and only update on enabled cycles.
- `network` generates `ce`, gates its FSM with it, and latches the
  1-cycle `start` pulse until the next enabled cycle.

## 5. Declaration order matters for port connections

`ce` was originally declared *after* the `generate` block that connected
it. Questa accepted the code but left the port floating (the compressor
saw `z`), so the enable never reached the datapath. Declare signals
before the instances that use them.

## 6. Width 16 encoding

`cfg[4:1]` is 4 bits, so integer width 16 is encoded as 0. `mac.sv` maps
0 to 16 explicitly.

## 7. Debug probe

Reading address `0x3FFE` streams internal signals over UART instead of
memory:

| word | signal |
|------|--------|
| 0 | `a_mem[0]` |
| 1 | `b_mem[0]` |
| 2 | `c_reg[0][15:0]` |
| 3 | `c_reg[0][31:16]` |
| 4 | DMA `read_buffer[0]` |
| 5 | `cfg_reg` |

This is what isolated "operands are fine but the accumulator is 0".

## 8. UART test-harness artifact

The status-letter sender is active until the first read request. A
letter still in flight can be glued to the first data word, so the very
first read after boot can look shifted. `test_formats.py` now does one
warm-up read and keeps the last four hex chars of over-long lines.

## 9. Build

`scripts/build_nipu.tcl` builds in a scratch directory and copies the
bitstream to `NIPU_FPGA/impl/pnr/NIPU_FPGA.fs`. The int/float split is
selected by the `network` parameters in `nipu_top.sv` (`USE_FLOAT`,
`INT_EN`, `FLOAT_ROWS`). Save the result as `NIPU_FPGA_int.fs` or
`NIPU_FPGA_float.fs` to match `scripts/test_formats.py`.
