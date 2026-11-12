`timescale 1ns/1ps
module float_mac_tb;
    logic        clk = 0;
    logic [3:0]  exp_w, mant_w;
    logic        has_inf;
    logic [15:0] a, b, c;
    logic [15:0] result;

    int errors = 0, tests = 0;

    float_mac dut(.clk(clk), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                  .a(a), .b(b), .c(c), .result(result));

    task automatic check(
        input logic [3:0] ew, input logic [3:0] mw, input logic hi,
        input logic [15:0] a_v, b_v, c_v,
        input logic [15:0] r_e
    );
        exp_w = ew; mant_w = mw; has_inf = hi;
        a = a_v; b = b_v; c = c_v; #1;
        tests++;
        if (result !== r_e) begin
            $display("FAIL ew=%0d mw=%0d hi=%b a=%04x b=%04x c=%04x  result=%04x(want %04x)",
                     ew, mw, hi, a_v, b_v, c_v, result, r_e);
            errors++;
        end else
            $display("PASS ew=%0d mw=%0d hi=%b  a=%04x b=%04x c=%04x -> %04x",
                     ew, mw, hi, a_v, b_v, c_v, result);
    endtask

    initial begin
        // ---- E4M3 (exp_w=4, mant_w=3, has_inf=0) ----
        check(4'd4, 4'd3, 1'b0, 16'h0038, 16'h0038, 16'h0038, 16'h0040); // 1+1=2
        check(4'd4, 4'd3, 1'b0, 16'h003C, 16'h0038, 16'h0000, 16'h003C); // 1.5×1+0=1.5
        check(4'd4, 4'd3, 1'b0, 16'h0018, 16'h0018, 16'h0000, 16'h0000); // 2^-4 × 2^-4 → 0
        check(4'd4, 4'd3, 1'b0, 16'h007E, 16'h0038, 16'h007E, 16'h007E); // 448+448 → 448 sat
        check(4'd4, 4'd3, 1'b0, 16'h007F, 16'h0038, 16'h0038, 16'h007F); // NaN

        // ---- E5M2 (exp_w=5, mant_w=2, has_inf=1) ----
        check(4'd5, 4'd2, 1'b1, 16'h003C, 16'h003C, 16'h003C, 16'h0040); // 1+1=2
        check(4'd5, 4'd2, 1'b1, 16'h007C, 16'h003C, 16'h0000, 16'h007C); // +Inf
        check(4'd5, 4'd2, 1'b1, 16'h007D, 16'h003C, 16'h003C, 16'h007F); // NaN→NaN
        check(4'd5, 4'd2, 1'b1, 16'h0000, 16'h0000, 16'h0000, 16'h0000); // zero

        // ---- BF16 (exp_w=8, mant_w=7, has_inf=1) ----
        check(4'd8, 4'd7, 1'b1, 16'h3F80, 16'h3F80, 16'h0000, 16'h3F80); // 1×1+0=1
        check(4'd8, 4'd7, 1'b1, 16'h4000, 16'h4000, 16'h0000, 16'h4080); // 2×2=4
        check(4'd8, 4'd7, 1'b1, 16'h3FC0, 16'h4000, 16'h0000, 16'h4040); // 1.5×2=3
        check(4'd8, 4'd7, 1'b1, 16'h7F81, 16'h3F80, 16'h3F80, 16'h7FFF); // NaN

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule