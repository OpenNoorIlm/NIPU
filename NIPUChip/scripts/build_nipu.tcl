# Gowin build for NIPU (int/float MAC config is set in nipu_top.sv parameters).
# Usage: gw_sh scripts/build_nipu.tcl
# Output: NIPU_FPGA/impl/pnr/NIPU_FPGA.fs
set repo /home/bismillah/Projects/NIPU/NIPUChip
set src  $repo/NIPU_FPGA/src
set bdir /tmp/opencode/nipu_build

file mkdir $bdir
cd $bdir
create_project -name NIPU_FPGA -pn GW2A-LV18PG256C8/I7 -device_version C -force
foreach f {nipu_pkg.sv nipu_top.sv network.sv mac.sv compressor4.sv int_mac.sv float_mac.sv dma.sv bram_ctrl.sv uart_rx.sv uart_tx.sv ddr3_controller.v gowin_rpll.v NIPU_FPGA.cst NIPU_FPGA.sdc} {
    add_file $src/$f
}
set_option -verilog_std sysv2017
set_option -top_module nipu_top
run syn
run pnr
file mkdir $repo/NIPU_FPGA/impl/pnr
file copy -force $bdir/NIPU_FPGA/impl/pnr/NIPU_FPGA.fs $repo/NIPU_FPGA/impl/pnr/NIPU_FPGA.fs
close_project
