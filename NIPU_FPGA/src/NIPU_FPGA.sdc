create_clock -name clk_100m -period 10.000 [get_nets {clk_100m}]
create_clock -name clk_400m -period 2.500 [get_nets {clk_400m}]
set_clock_groups -asynchronous -group [get_clocks {clk_100m}] -group [get_clocks {clk_400m}]
