#!/bin/bash
set -e
cd "$(dirname "$0")"

TB=${1:-network_tb}

vlog -work work \
    ../independentController/nipu_pkg.sv \
    ../independentController/ic.sv \
    chain.sv \
    grid.sv \
    network.sv \
    ../sparse/compressor4.sv \
    ../sparse/sparse_pe.sv \
    ../sparse/sparse_top.sv \
    ../int/int_mac.sv \
    ../float/float_mac.sv \
    network_tb.sv

vopt +acc work.$TB -o ${TB}_opt
vsim -c ${TB}_opt -do "run -all; quit"