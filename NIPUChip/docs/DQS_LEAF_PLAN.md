# Completing the open-source DDR3: the DQS -> leaf rewrite

## The blocker (verified)
nextpnr-gowin has NO `DQS` BEL. Your controller has 2 `DQS` cells.
That's the 5% that fails placement.

## The proven solution (verified from Gowin's own bitstream)
Gowin's OWN working DDR3 PHY (unpacked from ddr3_test.fs) does NOT use a
`DQS` primitive. It builds the entire strobe/data path from plain `OSER8`
cells (40 of them). nextpnr CAN place `OSER8`. So `DQS` is replaceable.

## What the DQS cell produces (from ddr3_controller.v usage)
- DQSW0    -> TCLK of DQ output OSER8   (write strobe, 0deg-ish)
- DQSW270  -> TCLK of DM output OSER8   (write strobe, 270deg)
- DQSR90   -> ICLK of DQ input IDES8    (read strobe, 90deg)
- WPOINT/RPOINT -> WADDR/RADDR of IDES8
- RBURST   -> read burst detect

These are phase-shifted clocks generated from FCLK using the DLL delay
steps (DLLSTEP for read, WSTEP for write).

## The replacement approach
Replace the 2 `DQS` cells with leaf primitives nextpnr can place:
- Use the PLL's clk_400m_90 for the 90-deg read clock (DQSR90)
- Use OSER8 (with FCLK=clk_400m) to generate the write strobe clocks
- Provide WPOINT/RPOINT as fixed/derived pointers
- RBURST from read-calibration logic

## Status of reverse-engineering
COMPLETE: analysis of DQS I/O + Gowin's OSER8-only PHY model.
NEXT: write the dqs_leaf replacement module + wire it in.

## Risk (honest)
The DQS phase-shift must match Gowin's timing (DLLSTEP/WSTEP ~25 steps @
0.025ns/step). Reproducing exact write/read strobe alignment without the
Gowin DLL calibration is the uncertain part. It may need on-chip
calibration to converge, which the controller's write-leveling /
read-calibration state machine already attempts.
