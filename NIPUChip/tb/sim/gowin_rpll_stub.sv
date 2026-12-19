// Simulation stubs for Gowin primitives (not synthesizable).
module Gowin_rPLL (output clkout, output clkoutp, output lock, output clkoutd, input clkin);
    assign clkout  = clkin;
    assign clkoutp = clkin;
    assign clkoutd = clkin;
    assign lock    = 1'b1;
endmodule
