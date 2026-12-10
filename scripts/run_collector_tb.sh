#!/bin/bash
set -e
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
vlib work 2>/dev/null || true
vlog -work work \
    independentController/nipu_pkg.sv \
    independentController/ic.sv \
    levels/collector.sv \
    levels/grid.sv \
    levels/chain.sv \
    sparse/network.sv \
    sparse/mac.sv \
    sparse/compressor4.sv \
    int/int_mac.sv \
    float/float_mac.sv \
    tb/collector_tb.sv
vopt +acc work.collector_tb -o collector_tb_opt
vsim -c collector_tb_opt -do "run -all; quit"
