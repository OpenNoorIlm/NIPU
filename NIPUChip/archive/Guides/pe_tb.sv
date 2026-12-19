`timescale 1ns/1ps
module pe_tb;
    logic clk = 0, rst_n = 0, clear = 0, is_float = 0;
    logic [4:0] int_width = 8;
    logic [3:0] exp_w = 4, mant_w = 3;
    logic has_inf = 0;
    logic a_valid = 0, b_valid = 0;
    logic signed [15:0] a_in = 0, b_in = 0;
    logic a_valid_out, b_valid_out;
    logic signed [15:0] a_out, b_out;
    logic signed [31:0] acc;

    int errors = 0, tests = 0;

    pe dut(.clk(clk), .rst_n(rst_n), .is_float(is_float), .int_width(int_width),
           .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf), .clear(clear),
           .a_valid(a_valid), .b_valid(b_valid), .a_in(a_in), .b_in(b_in),
           .a_valid_out(a_valid_out), .b_valid_out(b_valid_out),
           .a_out(a_out), .b_out(b_out), .acc(acc));

    always #5 clk = ~clk;

    task automatic check1_int(
        input logic signed [15:0] aa, bb,
        input logic signed [31:0] expected
    );
        is_float = 0; int_width = 5'd8;
        clear = 1; a_in = 0; b_in = 0; a_valid = 0; b_valid = 0;
        @(posedge clk);
        clear = 0; a_in = aa; b_in = bb; a_valid = 1; b_valid = 1;
        @(posedge clk);
        a_valid = 0; b_valid = 0;
        @(posedge clk); @(posedge clk);
        tests++;
        if (acc !== expected) begin
            $display("FAIL single INT a=%0d b=%0d acc=%0d(want %0d)", aa, bb, acc, expected);
            errors++;
        end else $display("PASS single INT a=%0d b=%0d -> %0d", aa, bb, acc);
    endtask

    task automatic check_n_int(
        input logic signed [15:0] a0_v, b0_v, a1_v, b1_v, a2_v, b2_v, a3_v, b3_v,
        input logic signed [31:0] expected
    );
        is_float = 0; int_width = 5'd8;
        clear = 1; a_in = 0; b_in = 0; a_valid = 0; b_valid = 0;
        @(posedge clk);
        clear = 0; a_in = a0_v; b_in = b0_v; a_valid = 1; b_valid = 1;
        @(posedge clk);
        a_in = a1_v; b_in = b1_v;
        @(posedge clk);
        a_in = a2_v; b_in = b2_v;
        @(posedge clk);
        a_in = a3_v; b_in = b3_v;
        @(posedge clk);
        a_valid = 0; b_valid = 0;
        @(posedge clk); @(posedge clk);
        tests++;
        if (acc !== expected) begin
            $display("FAIL four INT acc=%0d(want %0d)", acc, expected);
            errors++;
        end else $display("PASS four INT -> %0d", acc);
    endtask

    task automatic check_float(
        input logic [15:0] a_v, b_v,
        input logic [3:0] ew, mw,
        input logic hi,
        input logic [31:0] expected
    );
        is_float = 1; exp_w = ew; mant_w = mw; has_inf = hi;
        clear = 1; a_in = 0; b_in = 0; a_valid = 0; b_valid = 0;
        @(posedge clk);
        clear = 0; a_in = a_v; b_in = b_v; a_valid = 1; b_valid = 1;
        @(posedge clk);
        a_valid = 0; b_valid = 0;
        @(posedge clk); @(posedge clk);
        tests++;
        if (acc !== expected) begin
            $display("FAIL FLOAT ew=%0d mw=%0d a=%04x b=%04x acc=%08x(want %08x)",
                     ew, mw, a_v, b_v, acc, expected);
            errors++;
        end else $display("PASS FLOAT ew=%0d mw=%0d -> %08x", ew, mw, acc);
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        // ---- single MAC INT8 ----
        check1_int(16'sd3,  16'sd4,  32'sd12);
        check1_int(16'sd5,  16'sd6,  32'sd30);
        check1_int(-16'sd5, 16'sd6, -32'sd30);

        // ---- two-MAC accumulate ----
        check_n_int(16'sd3, 16'sd4, 16'sd5, 16'sd6, 16'sd0, 16'sd0, 16'sd0, 16'sd0, 32'sd42);

        // ---- four-MAC overflow test (would saturate at 16-bit) ----
        check_n_int(16'sd127, 16'sd127, 16'sd127, 16'sd127,
                    16'sd127, 16'sd127, 16'sd127, 16'sd127,
                    32'sd64516);

        // ---- FLOAT E4M3: 1.0 × 2.0 = 2.0 ----
        check_float(16'h0038, 16'h0040, 4'd4, 4'd3, 1'b0, 32'h0000_0040);

        // ---- FLOAT BF16: 1.5 × 2.0 = 3.0 ----
        check_float(16'h3FC0, 16'h4000, 4'd8, 4'd7, 1'b1, 32'h0000_4040);

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule