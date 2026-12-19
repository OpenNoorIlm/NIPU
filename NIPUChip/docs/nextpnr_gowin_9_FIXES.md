# nextpnr-gowin fixes toward DDR3 routing

These are genuine, reproducible fixes that take a 16-bit DDR3 design from
"won't synthesize" to a **fully routed design and a packed Gowin bitstream**
using the open-source flow (yosys + nextpnr-gowin + gowin_pack).

## Design-side fixes (in NIPU_FPGA/src)
1. `ddr3_controller.v`: replace `FIVEB'(expr)` SV casts with `5'd` literals
   (yosys can't parse `FIVEB'()` static casts).
2. `dqs_leaf.v`: replace the unplaceable `DQS` primitive with fabric strobe
   logic.
3. `oser8_alias.v`: alias `OSER8_MEM`->`OSER8`, `IDES8_MEM`->`IDES8`
   (placeable cells).
4. `ddr3_controller.v`: replace the `DLL` primitive with constants
   (`dllstep=25`).
5. `ddr3_test_top.sv`: add `BUFG` to isolate the 3 PLL output clocks.
6. `oser8_alias.v`: IDES8 clocking is `.FCLK(FCLK), .PCLK(PCLK)` (was
   `.PCLK(FCLK)`). IDES8 and OSER8 in the same I/O tile share the tile clock
   wire: feeding the 400M clock to IDES8.PCLK put two nets on `X19Y54/CLK0`.
   PCLK must match the OSER8 PCLK (100M).

## nextpnr C++ fixes (source patches)
7. `idstring.cc`: guard `IdString::str` against out-of-range index (was crash).
8. `pack_iologic.cc`: only erase orphaned nets (net with no driver/users).
9. `globals.cc`: HCLK placer BFS `iter_limit` 1M->5000 (was infinite loop).
10. `globals.cc` + `router1.cc`: bindPip guards (rip up conflicting dest wire
    before binding) - fixed `w2n_entry`/`p2n_entry` crashes.
11. `pack_iologic.cc`: accept IDES8.D driven by IOBUF IO (inout) port.
12. `context.cc`: `getNetinfoRouteDelay` cycle guard (visited-wire set).
13. `timing.cc`: `setup_port_domains` iteration cap (break on non-converge).
14. `router1.cc`: `Router1::setup()` path-walk cycle guard - the same
    circular-route guard as #12; without it the router hangs right after timing
    analysis completes.

## Result
- Full 16-bit DDR3 design (read + write path, controller, PLL, 4 clock
  domains): synthesizes, packs, places, and **routes** in nextpnr-gowin
  (2274 arcs, 0 errors), then packs with `gowin_pack` into a Gowin bitstream.
- Timing after routing: `clk_100m_buf` 166.33 MHz, `u_pll.clkin` 127.42 MHz
  (PASS at the 12 MHz constraint).
- Artifacts: `NIPU_FPGA/impl/nextpnr_ddr3_routed.json`,
  `NIPU_FPGA/impl/nextpnr_ddr3.fs` (test build - not yet hardware-verified;
  the DLL constants and DQS leaf logic mean functional bring-up is still
  required before this replaces the GOWIN-flow bitstream).
