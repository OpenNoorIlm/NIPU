create_project -name gowin_cli_test -pn GW2A-LV18PG256C8/I7 -device_version C -force
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/nextpnr_flow/demo.v
set_option -top_module demo
run syn
run pnr
