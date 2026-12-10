# DDR3 PHY Routing — Reverse-Engineered (Tang Primer 20K, GW2A-LV18PG256C8/I7)

Method: unpacked the known-good `ddr3_test.fs` (Gowin bitstream of your working
DDR3 test) with apycula's `gowin_unpack.py` -> structural netlist. Cross-referenced
the physical pin assignments from `ddr3_pins.cst` against the apycula chipdb pinout
(pin -> IOB name) and the Gowin device pin data (pin -> bank -> DQS group).

## The DDR3 pin -> IOB -> DQS-group map (authoritative)

The DDR3 PHY uses TWO byte lanes (banks 4 and 5), each with its own DQS strobe.

| Sig     | Pin | IOB     | Bank | DQS grp | Byte lane |
|---------|-----|---------|------|---------|-----------|
| DQ0     | G5  | IOB20A  | 5    | DQ5     | low byte  |
| DQ1     | F5  | IOB22A  | 5    | DQ5     | low byte  |
| DQ2     | F4  | IOB18A  | 5    | DQ5     | low byte  |
| DQ3     | F3  | IOB19A  | 5    | DQ5     | low byte  |
| DQ4     | E2  | IOB12A  | 5    | DQ5     | low byte  |
| DQ5     | C1  | IOB14A  | 5    | DQ5     | low byte  |
| DQ6     | E1  | IOB16A  | 5    | DQ5     | low byte  |
| DQ7     | B3  | IOB13A  | 5    | DQ5     | low byte  |
| DQS0    | G2/G3 | IOB21A/B | 5 | DQS5   | low byte DQS |
| DM0     | G1  | IOB24A  | 5    | DQ5     | low byte  |
| DQ8     | M3  | IOB42A  | 4    | DQ6     | high byte |
| DQ9     | K4  | IOB39A  | 4    | DQ6     | high byte |
| DQ10    | N2  | IOB41A  | 4    | DQ6     | high byte |
| DQ11    | L1  | IOB38A  | 4    | DQ6     | high byte |
| DQ12    | P4  | IOB45A  | 4    | DQ6     | high byte |
| DQ13    | H3  | IOB32A  | 4    | DQ6     | high byte |
| DQ14    | R1  | IOB44A  | 4    | DQ6     | high byte |
| DQ15    | M2  | IOB43A  | 4    | DQ6     | high byte |
| DQS1    | J5/K6 | IOB37A/B | 4  | DQS6   | high byte DQS |
| DM1     | K5  | IOB40A  | 4    | DQ6     | high byte |

## Key structural findings (from the unpacked bitstream)

1. **Every DQ/DQS pin** is an `IOBUF` cell in the I/O fabric, all at ROW 55
   (the DDR-capable bottom I/O bank), columns 12-45.
2. **The DQS strobe lanes** (IOB21=G2/G3, IOB37=J5/K6) are the ONLY pins with a
   dedicated `FCLK -> HCLK` clock connection. These are the DDR3 read/write
   strobe paths that need the delay-locked-loop calibration.
3. **The controller** is built from `OSER8` (output serializer) cells for the
   address/command/control pins + thousands of `DFFSE`/`LUT4` for the state
   machine. The DQ data uses `OSER8`/`IDES` IOLOGIC on the same row-55 bank.
4. **Two independent byte lanes** (bank 4 = DQ8-15+DQS1, bank 5 = DQ0-7+DQS0)
   each calibrated by their own DQS/DLL chain. This is why DDR3 needs per-lane
   write/read calibration.

## Why this matters for the open-source router (nextpnr)

- Gowin's own router placed these IOBUF/OSER8/IOLOGIC cells at specific
  row-55 columns and routed the DQS clock. That IS the routing you wanted.
- To reproduce it in nextpnr, you must instantiate the **leaf primitives**
  (`IOBUF`, `OSER8`, `IDES4`, `IOLOGIC`, `DLLDLY`) — which nextpnr-gowin CAN
  place — NOT the high-level `DQS` wrapper (which it cannot).
- The DQS pins (IOB21, IOB37) must be the ones given the `FCLK->HCLK`
  connection so the DQS clock is routed to the IOLOGIC.

## Files
- Unpacked bitstream: `NIPU_FPGA/src/ddr3_unpack.v` (735k lines, the full PHY)
- Pin data: `NIPU_FPGA/src/ddr3_pins.cst`, `IDE/data/device/GW2A-18C/PBGA256.json`
- Generator: `dqs_fuzz/ddr3_re_pinmap.py`
