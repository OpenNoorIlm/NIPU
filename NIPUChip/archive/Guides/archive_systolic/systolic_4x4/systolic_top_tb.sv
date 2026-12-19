`timescale 1ns/1ps
module systolic_top_tb;
    logic clk = 0, rst_n = 0, start = 0;
    logic host_we = 0, host_sel = 0;
    logic [3:0]  host_addr = 0;
    logic [15:0] host_wdata = 0;
    logic is_float = 0;
    logic [4:0]  int_width = 8;
    logic [3:0]  exp_w = 4, mant_w = 3;
    logic has_inf = 0;
    logic [511:0] c_mem;
    logic [31:0]  skip_total;
    logic done;

    int errors = 0, tests = 0;

    systolic_top dut(.*);
    always #5 clk = ~clk;

    function automatic logic signed [31:0] c_ij(input int i, input int j);
        c_ij = c_mem[(i*4 + j)*32 +: 32];
    endfunction

    task automatic write_mem(input logic sel, input int addr, input logic [15:0] data);
        host_we = 1; host_sel = sel; host_addr = addr[3:0]; host_wdata = data;
        @(posedge clk); host_we = 0;
    endtask

    task automatic clear_mem();
        for (int k = 0; k < 16; k++) begin
            write_mem(0, k, 16'd0);
            write_mem(1, k, 16'd0);
        end
    endtask

    task automatic check_c(input int i, input int j, input logic signed [31:0] expected);
        if (c_ij(i,j) !== expected) begin
            $display("FAIL C[%0d][%0d] = %0d (want %0d)", i, j, c_ij(i,j), expected);
            errors++;
        end
    endtask

    task automatic check_skip(input logic [31:0] expected);
        if (skip_total !== expected) begin
            $display("FAIL skip_total = %0d (want %0d)", skip_total, expected);
            errors++;
        end
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        // ---- Test 1: A × I = A, dense A × sparse B → 48 skips ----
        is_float = 0; int_width = 8;
        
        clear_mem(); // Prevent X's from uninitialized B rows
        
        // Load A (dense)
        write_mem(0,0,16'sd1);  write_mem(0,1,16'sd2);  write_mem(0,2,16'sd3);  write_mem(0,3,16'sd4);
        write_mem(0,4,16'sd5);  write_mem(0,5,16'sd6);  write_mem(0,6,16'sd7);  write_mem(0,7,16'sd8);
        write_mem(0,8,16'sd9);  write_mem(0,9,16'sd10); write_mem(0,10,16'sd11); write_mem(0,11,16'sd12);
        write_mem(0,12,16'sd13); write_mem(0,13,16'sd14); write_mem(0,14,16'sd15); write_mem(0,15,16'sd16);
        
        // Load B (identity/sparse)
        write_mem(1,0,16'sd1);  write_mem(1,5,16'sd1);  write_mem(1,10,16'sd1); write_mem(1,15,16'sd1);

        start = 1; @(posedge clk); start = 0;
        wait (done); @(posedge clk); #1;
        
        tests++;
        check_c(0,0,32'sd1);  check_c(0,1,32'sd2);  check_c(0,2,32'sd3);  check_c(0,3,32'sd4);
        check_c(1,0,32'sd5);  check_c(1,1,32'sd6);  check_c(1,2,32'sd7);  check_c(1,3,32'sd8);
        check_c(2,0,32'sd9);  check_c(2,1,32'sd10); check_c(2,2,32'sd11); check_c(2,3,32'sd12);
        check_c(3,0,32'sd13); check_c(3,1,32'sd14); check_c(3,2,32'sd15); check_c(3,3,32'sd16);
        check_skip(32'd48);
        if (errors == 0) $display("PASS test 1: A*I = A, 48 skips (75%% sparsity)");

        repeat (5) @(posedge clk);

        // ---- Test 2: ones × ones, dense → 0 skips ----
        clear_mem();
        for (int k = 0; k < 16; k++) begin
            write_mem(0, k, 16'sd1);
            write_mem(1, k, 16'sd1);
        end
        start = 1; @(posedge clk); start = 0;
        wait (done); @(posedge clk); #1;
        
        tests++;
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 4; j++)
                check_c(i, j, 32'sd4);
        check_skip(32'd0);
        if (errors == 0) $display("PASS test 2: ones * ones, 0 skips (dense)");

        repeat (5) @(posedge clk);

        // ---- Test 3: I × I = I, both sparse → 60 skips ----
        clear_mem();
        for (int k = 0; k < 16; k++) begin
            write_mem(0, k, (k%5 == 0) ? 16'sd1 : 16'sd0);
            write_mem(1, k, (k%5 == 0) ? 16'sd1 : 16'sd0);
        end
        start = 1; @(posedge clk); start = 0;
        wait (done); @(posedge clk); #1;
        
        tests++;
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < 4; j++)
                check_c(i, j, (i == j) ? 32'sd1 : 32'sd0);
        check_skip(32'd60);
        if (errors == 0) $display("PASS test 3: I*I = I, 60 skips (94%% sparsity)");

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule