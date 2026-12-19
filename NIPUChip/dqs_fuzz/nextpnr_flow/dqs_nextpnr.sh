#!/bin/bash
# nextpnr-gowin routing pipeline for the Tang Nano 20K (GW2A-LV18PG256C8/I7)
# Usage: ./dqs_nextpnr.sh <top.v> <topname> <pins.cst> [--routed-svg out.svg]
set -e
V=$1; TOP=$2; CST=$3; SVG=${4:-routed.svg}
NP=~/nextpnr/build/nextpnr-himbaechel
OUT=./${TOP}_routed.json

echo "=== 1. yosys -> ${TOP}.json ==="
yosys -p "
read_verilog -lib /usr/share/yosys/gowin/cells_xtra_gw2a.v
read_verilog -lib /usr/share/yosys/gowin/cells_sim.v
read_verilog $V
synth_gowin -top $TOP
write_json ${TOP}.json
"

echo ""
echo "=== 2. nextpnr place + route ==="
$NP --device GW2A-LV18PG256C8/I7 -o family=GW2A-18C -o cst=$CST \
  --json ${TOP}.json --top $TOP --write $OUT --routed-svg $SVG

echo ""
echo "=== 3. placement dump ==="
$NP --device GW2A-LV18PG256C8/I7 -o family=GW2A-18C -o cst=$CST \
  --json ${TOP}.json --top $TOP --post-route ~/nextpnr/python/dump_route.py

echo ""
echo "DONE. routed.json=$OUT  svg=$SVG"
