`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// int_mac_tb
//   Combinational unit testbench for int_mac, a signed 16x16 multiply-
//   accumulate with a 32-bit accumulator input.  int_width is fixed at 8.
//   `check` drives a, b and c, samples result one time unit later and
//   compares it with the expected value, then waits one clock.  Vectors
//   cover positive, negative and accumulating cases (including the
//   -128 * -1 corner).
// ---------------------------------------------------------------------------
module int_mac_tb;
    logic clk = 0;                   // clock (only used to space vectors)
    logic [4:0] int_width;            // integer width selector (set to 8)
    logic signed [15:0] a, b;         // MAC inputs
    logic signed [31:0] c;            // accumulator input
    logic signed [31:0] result;       // DUT result
    int errors = 0, tests = 0;        // scoreboard counters
    int_mac dut (.*);                // DUT with implicit connections
    always #5 clk = ~clk;             // 10 ns clock period
    task automatic check(input logic signed [15:0] aa, input logic signed [15:0] bb,
                         input logic signed [31:0] cc, input logic signed [31:0] exp);
        a = aa; b = bb; c = cc; int_width = 5'd8; // drive inputs, width = 8
        @(posedge clk); #1;                      // one pipeline stage inside int_mac
        tests++;
        if (result !== exp) begin                 // compare against expectation
            $display("FAIL: %0d*%0d + %0d = %0d (want %0d)", a, b, c, result, exp);
            errors++;
        end
        @(posedge clk);                          // space vectors by one clock
    endtask
    initial begin
        check(8'sd5, 8'sd6, 32'sd0, 32'sd30);      // 5*6 = 30
        check(8'sd1, 8'sd1, 32'sd1, 32'sd2);       // 1*1 + 1 = 2
        check(8'sd1, 8'sd2, 32'sd2, 32'sd4);       // 1*2 + 2 = 4
        check(-8'sd3, 8'sd4, 32'sd0, -32'sd12);    // -3*4 = -12
        check(8'sd1, 8'sd1, -32'sd5, -32'sd4);     // 1*1 - 5 = -4
        check(8'sd7, 8'sd9, 32'sd1, 32'sd64);      // 7*9 + 1 = 64
        check(8'sd127, 8'sd1, 32'sd0, 32'sd127);   // max positive 8-bit
        check(-8'sd128, 8'sd1, 32'sd0, -32'sd128); // min negative 8-bit
        check(-8'sd128, -8'sd1, 32'sd0, 32'sd128); // -128 * -1 corner
        // accumulate 1*1+2*2+3*3+4*4 = 30
        check(8'sd1, 8'sd1, 32'sd0, 32'sd1);       // acc = 1
        check(8'sd2, 8'sd2, 32'sd1, 32'sd5);       // acc = 1 + 4
        check(8'sd3, 8'sd3, 32'sd5, 32'sd14);      // acc = 5 + 9
        check(8'sd4, 8'sd4, 32'sd14, 32'sd30);     // acc = 14 + 16 = 30
        // Summary.
        if (errors == 0) $display("int_mac_tb: PASSED (%0d tests)", tests);
        else             $display("int_mac_tb: FAILED (%0d tests, %0d errors)", tests, errors);
        $finish;                                  // end simulation
    end
endmodule
