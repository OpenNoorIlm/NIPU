#!/bin/bash
set -e
cd ~/Projects/NIPU/dqs_fuzz/nextpnr_flow
NP=~/nextpnr/build/nextpnr-himbaechel

echo "=== 1. Yosys synthesis -> design.json ==="
yosys -p "
read_verilog -lib /usr/share/yosys/gowin/cells_xtra_gw2a.v
read_verilog -lib /usr/share/yosys/gowin/cells_sim.v
read_verilog dqs_top.v
synth_gowin -top dqs_top
write_json design.json
" 2>&1 | tail -4

echo ""
echo "=== 2. nextpnr place+route with constraints ==="
$NP --device GW2A-LV18PG256C8/I7 --vopt family=GW2A-18C \
  --cst pins.cst --json design.json --top dqs_top \
  --write routed.json 2>&1 | tail -30

echo ""
echo "=== 3. output ==="
ls -la routed.json 2>/dev/null
