cd /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/build_out
create_project -name demo -pn GW2A-LV18PG256C8/I7 -device_version C -force
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/demo.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/demo.cst
set_option -top_module demo
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/build_out/demo/impl/pnr/demo.fs /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/build_out/demo.fs
close_project