#!/bin/bash
set -e
cd ~/Projects/NIPU

echo "=== Renaming files ==="
mv sparse/sparse_pe.sv     sparse/mac.sv
mv sparse/sparse_top.sv    sparse/network.sv
mv levels/grid.sv          levels/chain.sv
mv levels/chain.sv         levels/grid.sv
mv levels/network.sv       levels/collector.sv
rm -f levels/nipu_collector.sv

echo "=== Patching module names ==="
# 1. mac.sv: sparse_pe -> mac
sed -i 's/^module sparse_pe /module mac /' sparse/mac.sv

# 2. network.sv: sparse_top -> network, sparse_pe x -> mac m
sed -i 's/^module sparse_top /module network /; s/sparse_pe pe(/mac m(/' sparse/network.sv

# 3. chain.sv (was grid): grid -> chain, sparse_top x -> network n0
sed -i 's/^module grid /module chain /; s/sparse_top x(/network n0(/' levels/chain.sv

# 4. grid.sv (was chain): chain -> grid, grid g0 -> chain c0
sed -i 's/^module chain /module grid /; s/grid g0(/chain c0(/' levels/grid.sv

# 5. collector.sv (was network): network -> collector, chain c0 -> grid g0
sed -i 's/^module network /module collector /; s/chain c0(/grid g0(/' levels/collector.sv

echo "=== Sanity check ==="
grep -H "^module" sparse/mac.sv sparse/network.sv levels/chain.sv levels/grid.sv levels/collector.sv
echo
echo "Done. Now copy fresh versions of nipu_pkg.sv, ic.sv, fpga_top.sv."