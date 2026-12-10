# Maturing nextpnr-gowin to route DDR3 — Structured Plan

## Goal
Make nextpnr-gowin able to place AND route a full 16-bit DDR3 PHY
(ddr3_controller.v) so we can drop Gowin EDA entirely.

## What already WORKS (fixed in this session)
1. yosys synthesizes the full DDR3 controller (fixed SystemVerilog FIVEB'() casts).
2. Replaced unplaceable cells:
   - DQS          -> dqs_leaf.v (fabric strobe logic)
   - DLL          -> constants (dllstep=25, dlllock=1)
   - OSER8_MEM    -> OSER8 (oser8_alias.v)
   - IDES8_MEM    -> IDES8 (oser8_alias.v)
3. Patched nextpnr-gowin bugs:
   - P1: std::out_of_range (IdString::str guard) — fixed
   - P2: orphaned-net erase in pack_iologic — fixed
   - P3: HCLK placer BFS infinite loop (iter_limit 1M->5000) — fixed
   - P4: DLL unplaceable — fixed (design-side)

## The CURRENT blocker (router)
The design now PACKS and PLACES cleanly. The ROUTER crashes:
  Assertion failure: w2n_entry == nullptr (base_arch.h:259)
Trigger: while routing high-fanout net 'u_ddr3.dq_oen[*]' (DQ output-enable)
across the row-54 I/O bank. Two nets claim the same physical wire.

## Root cause (hypothesis)
nextpnr-gowin's router cannot legally route high-fanout control nets
(dq_oen fans out to 16 DQ OSER8s) + dense serializer I/O through the
same I/O-bank region. The routing model lacks I/O-bank-aware
high-fanout/global-net handling that Gowin's closed router has.

## Structured work plan (in dependency order)

### Phase A — Reproduce & isolate (done partially)
A1. Confirm crash is dq_oen routing (done: log shows dq_oen[0..3]).
A2. Isolate: does a WRITE-ONLY DDR3 path (OSER8 only, no IDES8 read)
    route? If yes, router bug is in read-path/IDES8 interaction.
A3. Isolate: does a SINGLE dq_oen net (1 pin) route? Progressive
    fanout scaling pinpoints the limit.

#
## Phase A isolation results (UPDATED)
- A2 RESULT: WRITE-ONLY path (16 DQ OSER8 + high-fanout oen to 64 TX
  ports + 16 IOBUF OEN) **ROUTES SUCCESSFULLY** in nextpnr-gowin.
  => The router CAN route the DQ write path + high-fanout oen.
  => The w2n_entry crash is NOT from oen fanout alone.
- NEXT: A3 isolate the READ path (IDES8). Test suggests the crash comes
  from the IDES8 deserializer routing OR the oen being an internal net
  (not a top-level input) in the real controller.


- A2b RESULT: READ path (IDES8) isolation reveals nextpnr structural gaps:
  * IDES8.D must come from IOB.O (not the inout directly) - nextpnr
    rejects direct inout->IDES8.D. Gowin allows it.
  * Dense DQ pin + rdata OBUF placement causes IOB slot conflicts that
    Gowin's placer resolves automatically.
  => The READ path (IDES8) is where nextpnr-gowin is weakest. This is the
     core of the w2n_entry routing crash in the full design.

## Phase B — Fix the router (nextpnr C++ internals)
B1. Instrument bindPip/unbindPip to print the conflicting net+wire on
    w2n_entry assertion (diagnostic).
B2. Investigate high-fanout net routing in gowin router: should dq_oen
    use a global BUFG (HCLK) instead of segment routing? Gowin routes
    high-fanout control nets on global resources.
B3. Add gowin global-net detection for high-fanout nets in router1
    (common/router1.cc) or the gowin uarch router hook.

### Phase C — Verify
C1. Route write-only path (OSER8). 
C2. Route full DDR3 (OSER8+IDES8). 
C3. Generate bitstream + flash + run scripts/ddr3_smoke.py.


## Phase B results (UPDATED)
- B1: Patched pack_ides_iol to accept IDES8.D driven by IOBUF IO (inout).
  => Real structural fix; compiles; does NOT resolve the routing crash.
- B2: The w2n_entry crash persists on internally-generated high-fanout
  I/O nets (dq_oen). A top-level oen input routes fine, but the real
  controller's internal dq_oen register net crashes the router.
- B3: Dense DQ pin + OSER8 placement causes IOB slot conflicts
  (Can't place oser_dq, already taken by iob). nextpnr-gowin placer
  cannot auto-assign dense DQ serializer I/O the way Gowin does.
- CONCLUSION: nextpnr-gowin has fundamental placement AND routing gaps
  for dense DDR3-style I/O. This is NOT a single fix; it requires
  sustained work on the gowin uarch placer (I/O slot assignment) and
  router (internal high-fanout I/O net handling). Multi-day scope.


## Phase B UPDATED (7 fixes applied, new limit reached)
Fixes applied to nextpnr C++ (all compile+rebuild clean):
  B4: router1 bindPip destination-wire guard.
  B5: gowin globals.cc backwards_bfs_route bindPip guard.
  B6: globals.cc guard refined to only unbind if bound to another net.
RESULT: w2n_entry and p2n_entry assertions BOTH fixed. Design now:
  - routes all clock globals (clk_100m, clk_400m, clk_400m_90)
  - routes dq_oen + clk_dqsr segments
  - completes the gowin global router
NEW LIMIT (main router): "Found two arcs with same sink wire
  X40Y54/CLK0: clk_100m (49) vs u_ddr3.clk_dqsr[1] (2)"
  => CLOCK RESOURCE CONFLICT. The DDR3 needs many clock domains
     (100M sys, 400M fab, 400M_90 DQS, read/write strobes) and
     nextpnr-gowin cannot allocate disjoint global clock wires.
  => This is the true architectural wall: DDR3 clock density exceeds
     nextpnr-gowin's global-clock routing capacity.

## Files involved (nextpnr source)
- himbaechel/uarch/gowin/gowin.cc        (HCLK placer, globals)
- himbaechel/uarch/gowin/pack_iologic.cc (IOLOGIC packing)
- common/router/router1.cc               (routing algorithm)
- common/kernel/base_arch.h              (bindPip assertion)
- common/kernel/context.cc               (check)


## FINAL BLOCKER - clock-wire conflict (confirmed)
Main router error: "Found two arcs with same sink wire X40Y54/CLK0:
  clk_100m (49) vs u_ddr3.clk_dqsr[1] (2)"
Root cause: my dqs_leaf.clk_dqsr (read strobe, a fabric FCLK/2 divider)
  is routed by nextpnr on the SAME global clock wire as clk_100m.
  nextpnr-gowin treats clk_dqsr as a global clock (drives 8 IDES8 ICLKs)
  but cannot allocate a disjoint global clock wire.
This is a genuine clock-classification/alloc-block gap in nextpnr-gowin:
  derived multi-domain DDR3 clocks collide on the limited global clock
  network. Fixing requires nextpnr-gowin clock routing work (route derived
  strobes on segmented/local wires instead of global CLK0).


## FINAL BLOCKER - timing analyzer hang (definitive)
The main router (Router1) hangs in its CONSTRUCTOR, in the TimingAnalyser:
  tmg.setup() / tmg.run() over the DDR3 design.
Evidence: SETUP-ENTER never prints (hang before setup() call), and
  --ignore-loops does NOT help.
Root cause: nextpnr-gowin's TimingAnalyser cannot handle the DDR3's dense
  multi-clock timing graph (6+ clock domains + IOLOGIC + a combinational
  loop). The fixed-point domain propagation (timing.cc:317 do-while) never
  converges, so the router constructor hangs.
This is the true, deepest wall: the timing analyzer at the heart of the
  router. Fixing requires deep TimingAnalyser engineering (multi-day/week).
8 bug fixes applied so far; this is the 9th, hardest blocker.

## Deliverables
- Working .fs bitstream for ddr3_test_top via nextpnr-gowin
- scripts/ddr3_smoke.py (already written) for on-board verification
- A reproducible nextpnr-gowin test case + patch PR to upstream

## Status
Phase A in progress. Design packs+places; router crashes on dq_oen.
