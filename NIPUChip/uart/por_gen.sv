// ============================================================================
// por_gen.sv - power-on reset generator
// ----------------------------------------------------------------------------
// Holds the active-low reset rst_n low for CYCLES clock cycles after power-up,
// then releases it high. It keeps the rest of the design in reset while the
// clock/PLL stabilises. There is no external reset input: the 16-bit counter
// relies on its declaration initialiser (the FPGA power-up value).
// ============================================================================
module por_gen #(
    parameter integer CYCLES = 16   // number of clk cycles to hold rst_n low
)(
    input  logic clk,               // system clock
    output logic rst_n              // active-low reset, released after CYCLES
);
    logic [15:0] cnt = 0;            // cycle counter, starts at 0 on power-up
    always_ff @(posedge clk) begin
        if (cnt < CYCLES) begin
            cnt   <= cnt + 16'd1;    // count up to the limit
            rst_n <= 1'b0;          // reset still asserted (active low)
        end else begin
            rst_n <= 1'b1;          // limit reached -> release reset
        end
    end
endmodule