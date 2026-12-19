#!/bin/bash
set -e
cd "$(dirname "$0")"

# Use the first argument as the testbench name, or default to systolic_top_tb
TB=${1:-systolic_top_tb}

vlog -work work -f sources.f
vopt +acc work.$TB -o ${TB}_opt
vsim -c ${TB}_opt -do "run -all; quit"