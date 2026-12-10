`timescale 1ns/1ps
module int_mac_tb;
    logic        clk = 0;
    logic [4:0]  int_width = 8;
    logic signed [15:0] a = 0, b = 0;
    logic signed [31:0] c = 0;
    logic signed [31:0] result;

    int errors = 0, tests = 0;
    int_mac dut(.clk(clk), .int_width(int_width), .a(a), .b(b), .c(c), .result(result));

    task automatic check(
        input logic [4:0] w,
        input logic signed [15:0] a_v, b_v,
        input logic signed [31:0] c_v,
        input logic signed [31:0] r_e
    );
        int_width = w; a = a_v; b = b_v; c = c_v; #1;
        tests++;
        if (result !== r_e) begin
            $display("FAIL W=%0d a=%0d b=%0d c=%0d  result=%0d(want %0d)",
                     w, a_v, b_v, c_v, result, r_e);
            errors++;
        end else
            $display("PASS W=%0d a=%0d b=%0d c=%0d -> %0d", w, a_v, b_v, c_v, result);
    endtask

    initial begin
        // INT4 range [-8,7] — no saturation, full precision
        check(5'd4, 16'sd7,  16'sd7,  32'sd0, 32'sd49);
        check(5'd4, 16'sd3,  16'sd3,  32'sd1, 32'sd10);
        check(5'd4, 16'sd3,  16'sd2,  32'sd0, 32'sd6);
        check(5'd4, -16'sd8, 16'sd1,  32'sd0, -32'sd8);
        check(5'd4, -16'sd8, -16'sd1, 32'sd0, 32'sd8);

        // INT8
        check(5'd8, 16'sd100,  16'sd2,   32'sd0, 32'sd200);
        check(5'd8, 16'sd127,  16'sd127, 32'sd0, 32'sd16129);
        check(5'd8, -16'sd128, 16'sd1,   32'sd0, -32'sd128);
        check(5'd8, 16'sd10,   16'sd10,  32'sd100, 32'sd200);

        // INT16
        check(5'd16, 16'sd100,   16'sd100, 32'sd0, 32'sd10000);
        check(5'd16, 16'sd1000,  16'sd100, 32'sd0, 32'sd100000);
        check(5'd16, -16'sd1000, 16'sd100, 32'sd0, -32'sd100000);
        check(5'd16, -16'sd32768, 16'sd1,  32'sd0, -32'sd32768);
        check(5'd16, 16'sd32767, 16'sd32767, 32'sd0, 32'sd1073676289);

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule