create_project -name proj_test_01_in_DQSIN -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_01_in_DQSIN.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_01_in_DQSIN.cst
set_option -top_module test_01_in_DQSIN
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_01_in_DQSIN/impl/pnr/test_01_in_DQSIN.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_01_in_DQSIN.fs
close_project
create_project -name proj_test_02_in_RESET -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_02_in_RESET.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_02_in_RESET.cst
set_option -top_module test_02_in_RESET
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_02_in_RESET/impl/pnr/test_02_in_RESET.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_02_in_RESET.fs
close_project
create_project -name proj_test_03_in_HOLD -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_03_in_HOLD.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_03_in_HOLD.cst
set_option -top_module test_03_in_HOLD
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_03_in_HOLD/impl/pnr/test_03_in_HOLD.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_03_in_HOLD.fs
close_project
create_project -name proj_test_04_in_RLOADN -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_04_in_RLOADN.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_04_in_RLOADN.cst
set_option -top_module test_04_in_RLOADN
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_04_in_RLOADN/impl/pnr/test_04_in_RLOADN.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_04_in_RLOADN.fs
close_project
create_project -name proj_test_05_in_WLOADN -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_05_in_WLOADN.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_05_in_WLOADN.cst
set_option -top_module test_05_in_WLOADN
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_05_in_WLOADN/impl/pnr/test_05_in_WLOADN.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_05_in_WLOADN.fs
close_project
create_project -name proj_test_06_in_RMOVE -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_06_in_RMOVE.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_06_in_RMOVE.cst
set_option -top_module test_06_in_RMOVE
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_06_in_RMOVE/impl/pnr/test_06_in_RMOVE.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_06_in_RMOVE.fs
close_project
create_project -name proj_test_07_in_WMOVE -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_07_in_WMOVE.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_07_in_WMOVE.cst
set_option -top_module test_07_in_WMOVE
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_07_in_WMOVE/impl/pnr/test_07_in_WMOVE.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_07_in_WMOVE.fs
close_project
create_project -name proj_test_08_in_PCLK -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_08_in_PCLK.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_08_in_PCLK.cst
set_option -top_module test_08_in_PCLK
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_08_in_PCLK/impl/pnr/test_08_in_PCLK.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_08_in_PCLK.fs
close_project
create_project -name proj_test_09_in_FCLK -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_09_in_FCLK.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_09_in_FCLK.cst
set_option -top_module test_09_in_FCLK
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_09_in_FCLK/impl/pnr/test_09_in_FCLK.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_09_in_FCLK.fs
close_project
create_project -name proj_test_10_in_DLLSTEP -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_10_in_DLLSTEP.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_10_in_DLLSTEP.cst
set_option -top_module test_10_in_DLLSTEP
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_10_in_DLLSTEP/impl/pnr/test_10_in_DLLSTEP.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_10_in_DLLSTEP.fs
close_project
create_project -name proj_test_11_in_WSTEP -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_11_in_WSTEP.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_11_in_WSTEP.cst
set_option -top_module test_11_in_WSTEP
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_11_in_WSTEP/impl/pnr/test_11_in_WSTEP.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_11_in_WSTEP.fs
close_project
create_project -name proj_test_12_in_RCLKSEL -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_12_in_RCLKSEL.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_12_in_RCLKSEL.cst
set_option -top_module test_12_in_RCLKSEL
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_12_in_RCLKSEL/impl/pnr/test_12_in_RCLKSEL.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_12_in_RCLKSEL.fs
close_project
create_project -name proj_test_13_in_READ -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_13_in_READ.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_13_in_READ.cst
set_option -top_module test_13_in_READ
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_13_in_READ/impl/pnr/test_13_in_READ.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_13_in_READ.fs
close_project
create_project -name proj_test_14_out_DQSR90 -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_14_out_DQSR90.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_14_out_DQSR90.cst
set_option -top_module test_14_out_DQSR90
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_14_out_DQSR90/impl/pnr/test_14_out_DQSR90.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_14_out_DQSR90.fs
close_project
create_project -name proj_test_15_out_DQSW0 -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_15_out_DQSW0.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_15_out_DQSW0.cst
set_option -top_module test_15_out_DQSW0
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_15_out_DQSW0/impl/pnr/test_15_out_DQSW0.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_15_out_DQSW0.fs
close_project
create_project -name proj_test_16_out_DQSW270 -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_16_out_DQSW270.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_16_out_DQSW270.cst
set_option -top_module test_16_out_DQSW270
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_16_out_DQSW270/impl/pnr/test_16_out_DQSW270.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_16_out_DQSW270.fs
close_project
create_project -name proj_test_17_out_RBURST -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_17_out_RBURST.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_17_out_RBURST.cst
set_option -top_module test_17_out_RBURST
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_17_out_RBURST/impl/pnr/test_17_out_RBURST.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_17_out_RBURST.fs
close_project
create_project -name proj_test_18_out_WPOINT -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_18_out_WPOINT.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_18_out_WPOINT.cst
set_option -top_module test_18_out_WPOINT
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_18_out_WPOINT/impl/pnr/test_18_out_WPOINT.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_18_out_WPOINT.fs
close_project
create_project -name proj_test_19_out_RPOINT -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_19_out_RPOINT.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_19_out_RPOINT.cst
set_option -top_module test_19_out_RPOINT
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_19_out_RPOINT/impl/pnr/test_19_out_RPOINT.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_19_out_RPOINT.fs
close_project
create_project -name proj_test_20_out_RVALID -pn GW2A-LV18PG256C8/I7
set_device -device GW2A-LV18PG256C8/I7 -name GW2A-18C
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_20_out_RVALID.v
add_file /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_20_out_RVALID.cst
set_option -top_module test_20_out_RVALID
run syn
run pnr
file copy -force /home/bismillah/Projects/NIPU/dqs_fuzz/proj_test_20_out_RVALID/impl/pnr/test_20_out_RVALID.fs /home/bismillah/Projects/NIPU/dqs_fuzz/tests/test_20_out_RVALID.fs
close_project
