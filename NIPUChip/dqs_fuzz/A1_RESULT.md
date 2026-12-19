# A1 RESULT — nextpnr-gowin routes a DDR3 leaf-primitive PHY ✅

## What was proven
A DDR3 PHY written from **leaf primitives** (OSER8 + IOBUF + IOLOGIC) — the
exact cells Gowin's own DDR3 bitstream uses (verified by unpacking ddr3_test.fs)
— IS placeable and routable by **nextpnr-himbaechel** for GW2A-LV18PG256C8/I7.

## The design (ddr3_phy_leaf.v)
One bidirectional DQ pin: `OSER8` serializes 8-bit write data -> DDR output,
`IOBUF` drives/reads the pin, a second `OSER8` generates the DQS strobe.
Built so it can be extended to all 16 DQ + 2 DQS + DM pins.

## Key cells and the OSER8/IDES8 port lists (from cells_sim.v)
```
OSER8: D0-D7, TX0-TX3, FCLK, PCLK, RESET, Q0, Q1   (no TCLK!)
IDES8: D, ICLK, FCLK, PCLK, WADDR[2:0], RADDR[2:0], RESET, CALIB, Q0-Q7
```

## nextpnr result (verified placement)
```
u_phy.oser_dq     -> X1Y54/IOLOGICAO   (DQ output serializer)
u_phy.oser_dqs    -> X6Y54/IOLOGICAO   (DQS output serializer)
u_phy.dq_iobuf    -> X1Y54/IOBA        (DQ bidirectional buffer)
rdata_OBUF*       -> X8..X44Y54/IOBA
wdata_IBUF*       -> X17..X31Y54/IOBA
```
Routing: 36 arcs, Router1 0.68s, "Program finished normally."

## Commands
```
# synthesize
yosys -p "read_verilog -lib /usr/share/yosys/gowin/cells_xtra_gw2a.v; \
  read_verilog -lib /usr/share/yosys/gowin/cells_sim.v; \
  read_verilog ddr3_phy_leaf.v; read_verilog ddr3_phy_top.v; \
  synth_gowin -top ddr3_phy_top; write_json ddr3_phy.json"
# place + route
~/nextpnr/build/nextpnr-himbaechel \
  --device GW2A-LV18PG256C8/I7 -o family=GW2A-18C -o cst=ddr3_phy.cst \
  --json ddr3_phy.json --top ddr3_phy_top --write ddr3_phy_routed.json
```

## Why this matters
The blocker that stopped nextpnr from routing a raw `DQS` cell is GONE when
using leaf primitives. This is the path to a full open-source DDR3 PHY that
does NOT depend on Gowin EDA's router.

## Next (to finish A1)
Extend to the full 16-DQ + 2-DQS PHY using the reverse-engineered pin map:
- DQ0-7 (bank5/DQ5) + DQS0=IOB21, DM0
- DQ8-15 (bank4/DQ6) + DQS1=IOB37, DM1
Add the DLLDLY delay chains for DQS calibration.
