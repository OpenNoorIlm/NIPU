`timescale 1ns/1ps
module systolic_4x4_tb;
    logic clk = 0, rst_n = 0, start = 0, is_float = 0;
    logic [4:0] int_width = 8;
    logic [3:0] exp_w = 4, mant_w = 3;
    logic has_inf = 0;
    logic [63:0] a_in = 0, b_in = 0;
    logic [3:0]  a_valid = 0, b_valid = 0;
    logic [511:0] c_out;
    logic         done;

    int errors = 0, tests = 0;

    systolic_4x4 dut(.clk(clk), .rst_n(rst_n), .start(start), .is_float(is_float),
                     .int_width(int_width), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                     .a_in(a_in), .a_valid(a_valid), .b_in(b_in), .b_valid(b_valid),
                     .c_out(c_out), .done(done));

    always #5 clk = ~clk;

    function automatic logic [63:0] pack(
        input logic signed [15:0] v0, v1, v2, v3
    );
        pack = {v3[15:0], v2[15:0], v1[15:0], v0[15:0]};
    endfunction

    function automatic logic signed [31:0] c_ij(input int i, input int j);
        c_ij = c_out[(i*4 + j)*32 +: 32];
    endfunction

    task automatic check_c(input int i, input int j, input logic signed [31:0] expected);
        if (c_ij(i,j) !== expected) begin
            $display("FAIL C[%0d][%0d] = %0d (want %0d)", i, j, c_ij(i,j), expected);
            errors++;
        end
    endtask

    // Stream 4 cycles of A and B, wait for done, check 16 cells
    task automatic run_test(
        input logic signed [15:0] A00, A01, A02, A03,
        input logic signed [15:0] A10, A11, A12, A13,
        input logic signed [15:0] A20, A21, A22, A23,
        input logic signed [15:0] A30, A31, A32, A33,
        input logic signed [15:0] B00, B01, B02, B03,
        input logic signed [15:0] B10, B11, B12, B13,
        input logic signed [15:0] B20, B21, B22, B23,
        input logic signed [15:0] B30, B31, B32, B33
    );
        start = 1; a_valid = 0; b_valid = 0; a_in = 0; b_in = 0;
        @(posedge clk);
        start = 0;

        // cycle 0: A[*][0], B[0][*]
        a_valid = 4'b1111; b_valid = 4'b1111;
        a_in = pack(A00, A10, A20, A30);
        b_in = pack(B00, B01, B02, B03);
        @(posedge clk);

        // cycle 1
        a_in = pack(A01, A11, A21, A31);
        b_in = pack(B10, B11, B12, B13);
        @(posedge clk);

        // cycle 2
        a_in = pack(A02, A12, A22, A32);
        b_in = pack(B20, B21, B22, B23);
        @(posedge clk);

        // cycle 3
        a_in = pack(A03, A13, A23, A33);
        b_in = pack(B30, B31, B32, B33);
        @(posedge clk);

        a_valid = 0; b_valid = 0;
        wait (done);
        #1;
        // done fires at cycle 10; c_out is already final
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        // -------- Test 1: A × I = A --------
        run_test(
            16'sd1, 16'sd2, 16'sd3, 16'sd4,
            16'sd5, 16'sd6, 16'sd7, 16'sd8,
            16'sd9, 16'sd10,16'sd11,16'sd12,
            16'sd13,16'sd14,16'sd15,16'sd16,
            16'sd1, 16'sd0, 16'sd0, 16'sd0,
            16'sd0, 16'sd1, 16'sd0, 16'sd0,
            16'sd0, 16'sd0, 16'sd1, 16'sd0,
            16'sd0, 16'sd0, 16'sd0, 16'sd1
        );
        tests++;
        check_c(0,0,32'sd1);  check_c(0,1,32'sd2);  check_c(0,2,32'sd3);  check_c(0,3,32'sd4);
        check_c(1,0,32'sd5);  check_c(1,1,32'sd6);  check_c(1,2,32'sd7);  check_c(1,3,32'sd8);
        check_c(2,0,32'sd9);  check_c(2,1,32'sd10); check_c(2,2,32'sd11); check_c(2,3,32'sd12);
        check_c(3,0,32'sd13); check_c(3,1,32'sd14); check_c(3,2,32'sd15); check_c(3,3,32'sd16);
        if (errors == 0) $display("PASS test 1 (A*I = A)");
        else             $display("Test 1 had %0d errors", errors);
        repeat (3) @(posedge clk);

        // -------- Test 2: I × B = B --------
        run_test(
            16'sd1, 16'sd0, 16'sd0, 16'sd0,
            16'sd0, 16'sd1, 16'sd0, 16'sd0,
            16'sd0, 16'sd0, 16'sd1, 16'sd0,
            16'sd0, 16'sd0, 16'sd0, 16'sd1,
            16'sd1, 16'sd2, 16'sd3, 16'sd4,
            16'sd5, 16'sd6, 16'sd7, 16'sd8,
            16'sd9, 16'sd10,16'sd11,16'sd12,
            16'sd13,16'sd14,16'sd15,16'sd16
        );
        tests++;
        check_c(0,0,32'sd1);  check_c(0,1,32'sd2);  check_c(0,2,32'sd3);  check_c(0,3,32'sd4);
        check_c(1,0,32'sd5);  check_c(1,1,32'sd6);  check_c(1,2,32'sd7);  check_c(1,3,32'sd8);
        check_c(2,0,32'sd9);  check_c(2,1,32'sd10); check_c(2,2,32'sd11); check_c(2,3,32'sd12);
        check_c(3,0,32'sd13); check_c(3,1,32'sd14); check_c(3,2,32'sd15); check_c(3,3,32'sd16);
        if (errors == 0) $display("PASS test 2 (I*B = B)");

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule