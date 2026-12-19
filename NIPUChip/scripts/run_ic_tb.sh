#!/bin/bash
# Compile + run ic_tb from project root. Works no matter what directory you invoke it from.
set -e

# Force cwd to project root (parent of this scripts/ dir)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Sanity check — fail early with clear error if files are missing
for f in independentController/nipu_pkg.sv independentController/ic.sv tb/ic_tb.sv; do
    if [ ! -f "$f" ]; then
        echo "ERROR: missing $f (run from project root)"
        exit 1
    fi
done

# Compile
vlib work 2>/dev/null || true   # already-exists warning is fine
vlog -work work \
    independentController/nipu_pkg.sv \
    independentController/ic.sv \
    tb/ic_tb.sv

# Optimize
vopt +acc work.ic_tb -o ic_tb_opt

# Run headless, exit cleanly
vsim -c ic_tb_opt -do "run -all; quit"