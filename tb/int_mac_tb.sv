`timescale 1ns/1ps
module int_mac_tb;
    logic clk = 0;
    logic [4:0] int_width;
    logic signed [15:0] a, b;
    logic signed [31:0] c;
    logic signed [31:0] result;
    int errors = 0, tests = 0;
    int_mac dut (.*);
    always #5 clk = ~clk;
    task automatic check(input logic signed [15:0] aa, input logic signed [15:0] bb,
                         input logic signed [31:0] cc, input logic signed [31:0] exp);
        a = aa; b = bb; c = cc; int_width = 5'd8;
        #1;
        tests++;
        if (result !== exp) begin
            $display("FAIL: %0d*%0d + %0d = %0d (want %0d)", a, b, c, result, exp);
            errors++;
        end
        @(posedge clk);
    endtask
    initial begin
        check(8'sd5, 8'sd6, 32'sd0, 32'sd30);
        check(8'sd1, 8'sd1, 32'sd1, 32'sd2);
        check(8'sd1, 8'sd2, 32'sd2, 32'sd4);
        check(-8'sd3, 8'sd4, 32'sd0, -32'sd12);
        check(8'sd1, 8'sd1, -32'sd5, -32'sd4);
        check(8'sd7, 8'sd9, 32'sd1, 32'sd64);
        check(8'sd127, 8'sd1, 32'sd0, 32'sd127);
        check(-8'sd128, 8'sd1, 32'sd0, -32'sd128);
        check(-8'sd128, -8'sd1, 32'sd0, 32'sd128);
        // accumulate 1*1+2*2+3*3+4*4 = 30
        check(8'sd1, 8'sd1, 32'sd0, 32'sd1);
        check(8'sd2, 8'sd2, 32'sd1, 32'sd5);
        check(8'sd3, 8'sd3, 32'sd5, 32'sd14);
        check(8'sd4, 8'sd4, 32'sd14, 32'sd30);
        if (errors == 0) $display("int_mac_tb: PASSED (%0d tests)", tests);
        else             $display("int_mac_tb: FAILED (%0d tests, %0d errors)", tests, errors);
        $finish;
    end
endmodule
