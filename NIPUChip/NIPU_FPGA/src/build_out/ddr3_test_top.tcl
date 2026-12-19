cd /home/bismillah/Projects/NIPU/NIPU_FPGA/src/build_out
create_project -name ddr3_test_top -pn GW2A-LV18PG256C8/I7 -device_version C -force
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/ddr3_test_top.sv
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/ddr3_controller.v
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/gowin_rpll.v
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/uart_tx.sv
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/uart_rx.sv
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/prims.v
add_file /home/bismillah/Projects/NIPU/NIPU_FPGA/src/ddr3_pins.cst
set_option -verilog_std sysv2017
set_option -top_module ddr3_test_top
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/NIPU_FPGA/src/build_out/ddr3_test_top/impl/pnr/ddr3_test_top.fs /home/bismillah/Projects/NIPU/NIPU_FPGA/src/build_out/ddr3_test_top.fs
close_project