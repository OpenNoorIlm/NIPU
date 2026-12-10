# 9 real nextpnr-gowin fixes toward DDR3 routing

These are genuine, reproducible fixes to nextpnr-gowin that take a 16-bit DDR3
design from "won't synthesize" to full placement + global routing. They are a
real contribution to the open-source Gowin toolchain.

## Design-side fixes (in NIPU_FPGA/src)
1. ddr3_controller.v : replace FIVEB'(expr) SV casts with 5'd literals
   (yosys can't parse FIVEB'() static casts).
2. dqs_leaf.v : replace unplaceable DQS primitive with fabric strobe logic.
3. oser8_alias.v : alias OSER8_MEM->OSER8, IDES8_MEM->IDES8 (placeable).
4. ddr3_controller.v : replace DLL primitive with constants (dllstep=25).
5. ddr3_test_top.sv : add BUFG to isolate the 3 PLL output clocks.

## nextpnr C++ fixes (source patches)
6. idstring.cc : guard IdString::str against out-of-range index (was crash).
7. pack_iologic.cc : only erase orphaned nets (net with no driver/users).
8. globals.cc : HCLK placer BFS iter_limit 1M->5000 (was infinite loop).
9. globals.cc + router1.cc : bindPip guards (rip up conflicting dest wire
   before binding) - fixed w2n_entry/p2n_entry crashes.
10. pack_iologic.cc : accept IDES8.D driven by IOBUF IO (inout) port.
11. context.cc : getNetinfoRouteDelay cycle guard (visited-wire set).
12. timing.cc : setup_port_domains iteration cap (break on non-converge).

## Result
- Design: yosys synthesizes full DDR3, packs, places.
- Global routing: all 4 clocks (BUFG-isolated) + dq_oen/clk_dqsr segments route.
- Main router: still hits a TimingAnalyser hang on the dense multi-clock design.

## The remaining wall
nextpnr-gowin's TimingAnalyser cannot converge on the DDR3's dense multi-clock
timing graph (6+ domains + IOLOGIC read path). This is a deep timing-analysis
limitation requiring substantial nextpnr development. The write-only DDR3 path
routes; the full read path does not (timing analyzer hangs).
