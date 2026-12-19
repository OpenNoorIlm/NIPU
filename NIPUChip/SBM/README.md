# SBM - Super Bandwidth Memory (FPGA prototype)

The SBM controller as implemented and tested on the Tang Primer 20K. It is
parameterised by the chip-level constants so the prototype and the chip
target (`../../SBM`) share one architecture.

## Parameters

| parameter | prototype value | chip target |
|---|---|---|
| LANES | 100 (modeled) | 1000 |
| LANE_BPS | 16 Gbps (modeled) | 16 Gbps |
| model bandwidth | 200 GB/s | 2 TB/s |
| physical backing | DDR3 128 MB, 16-bit @ 400 MHz DDR (1.6 GB/s) | stacked DRAM |
| cache | on-chip BSRAM (near-network operand tiles) | BSRAM |

The lane model is a register-level accounting unit: the controller tracks
transactions against LANES x LANE_BPS while the physical transport is the
Tang's DDR3/BSRAM. That keeps protocol and cache policy honest and testable
now, and makes the chip version a parameter change.

## Blocks

    host link (binary, checksummed)
        |
    command queue          - one entry per job (base, count, precision, activation, mode)
        |
    tile table             - tile descriptor -> SBM address range
        |
    cache policy           - operand tiles pinned in BSRAM; results written back
        |
    lane model             - bandwidth accounting (LANES x LANE_BPS)
        |
    DDR3 backend           - native memory stand-in (1.6 GB/s)

## Protocol rules (carried over from the verified design)

- Explicit commands only: CLEAR / LOAD / RUN / READ. No hidden retries or resets.
- One memory-port owner at a time; data is consumed only by its owner (acked handshake).
- Bulk transfers are binary and verified; a corrupted stream is rewritten, never used.
- Tiles are the unit of scheduling: one command runs a whole tile.

## Milestones

1. Command queue + tile table in RTL, driving the existing DMA. (next)
2. BSRAM cache policy for operand tiles.
3. Lane model registers reporting modeled vs physical bandwidth.
4. Full sweep + random suites through the SBM path, then the chip target reuses it.

## Integration note

Wiring sbm_ctrl into nipu_top (CONFIG sub-address 0x5Bxx, DMA start OR-ed,
clear joined with the network reset) pushed synthesis to 25,212 LUTs against
the GW2A-18C's 20,736 (the standalone two-network top was 13,595). The
integration was reverted; sbm_ctrl stays a standalone, simulated block until
the top's logic budget is freed (e.g. sharing the parser/config decode or
trimming the second network's float resources).
