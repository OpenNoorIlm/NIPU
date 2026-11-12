`timescale 1ns/1ps
module dot4_tb;
    logic        clk = 0, rst_n = 0, start = 0, is_float = 0;
    logic [4:0]  int_width = 8;
    logic [3:0]  exp_w = 4, mant_w = 3;
    logic        has_inf = 0;
    logic [15:0] a0, a1, a2, a3, b0, b1, b2, b3;
    logic signed [15:0] result;
    logic        done;

    int errors = 0, tests = 0;

    dot4 dut(.clk(clk), .rst_n(rst_n), .start(start), .is_float(is_float),
             .int_width(int_width), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
             .a0(a0), .a1(a1), .a2(a2), .a3(a3),
             .b0(b0), .b1(b1), .b2(b2), .b3(b3),
             .result(result), .done(done));

    always #5 clk = ~clk;

    task automatic run_dot(
        input logic        is_flt,
        input logic [4:0]  iw,
        input logic [3:0]  ew, mw,
        input logic        hi,
        input logic [15:0] aa0, aa1, aa2, aa3,
        input logic [15:0] bb0, bb1, bb2, bb3,
        input logic signed [15:0] expected
    );
        is_float = is_flt; int_width = iw;
        exp_w = ew; mant_w = mw; has_inf = hi;
        a0 = aa0; a1 = aa1; a2 = aa2; a3 = aa3;
        b0 = bb0; b1 = bb1; b2 = bb2; b3 = bb3;
        start = 1; @(posedge clk); start = 0;
        repeat (4) @(posedge clk);
        #1;
        tests++;
        if (result !== expected) begin
            $display("FAIL: result=%04x want %04x", result, expected);
            errors++;
        end else
            $display("PASS: result=%04x", result);
        repeat (3) @(posedge clk);
    endtask

    initial begin
        rst_n = 0; #20; rst_n = 1; #10;

        // 1: INT8 [1,2,3,4]·[5,6,7,8] = 70
        run_dot(0, 5'd8, 4'd4, 4'd3, 1'b0,
                16'sd1, 16'sd2, 16'sd3, 16'sd4,
                16'sd5, 16'sd6, 16'sd7, 16'sd8,
                16'sd70);
        // 2: INT8 [1,2,3,4]·[1,2,3,4] = 30
        run_dot(0, 5'd8, 4'd4, 4'd3, 1'b0,
                16'sd1, 16'sd2, 16'sd3, 16'sd4,
                16'sd1, 16'sd2, 16'sd3, 16'sd4,
                16'sd30);
        // 3: INT8 [10×4]·[10×4] = 400 — now correct
        run_dot(0, 5'd8, 4'd4, 4'd3, 1'b0,
                16'sd10, 16'sd10, 16'sd10, 16'sd10,
                16'sd10, 16'sd10, 16'sd10, 16'sd10,
                16'sd400);
        // 4: INT4 [2,3,1,1]·[2,3,1,1] = 15 — no int_width sat
        run_dot(0, 5'd4, 4'd4, 4'd3, 1'b0,
                16'sd2, 16'sd3, 16'sd1, 16'sd1,
                16'sd2, 16'sd3, 16'sd1, 16'sd1,
                16'sd15);
        // 5: E4M3 [1,2,3,4]·[1,1,1,1] = 10
        run_dot(1, 5'd8, 4'd4, 4'd3, 1'b0,
                16'h0038, 16'h0040, 16'h0044, 16'h0048,
                16'h0038, 16'h0038, 16'h0038, 16'h0038,
                16'h0052);
        // 6: BF16 [1,2,3,4]·[1,1,1,1] = 10
        run_dot(1, 5'd8, 4'd8, 4'd7, 1'b1,
                16'h3F80, 16'h4000, 16'h4040, 16'h4080,
                16'h3F80, 16'h3F80, 16'h3F80, 16'h3F80,
                16'h4120);
        // 7: INT8 overflow → saturate at dot4 output (64516 → 32767)
        run_dot(0, 5'd8, 4'd4, 4'd3, 1'b0,
                16'sd127, 16'sd127, 16'sd127, 16'sd127,
                16'sd127, 16'sd127, 16'sd127, 16'sd127,
                16'sh7FFF);

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule