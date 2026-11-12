`timescale 1ns/1ps
module compressor4_tb;
    logic clk = 0, rst_n = 0, load = 0;
    logic signed [15:0] v0=0, v1=0, v2=0, v3=0;
    logic signed [15:0] out_val;
    logic [1:0] out_idx;
    logic out_valid, done;
    int errors = 0, tests = 0;

    compressor4 dut(.*);
    always #5 clk = ~clk;

    task automatic run_case(
        input logic signed [15:0] a, b, c, d,
        input int exp_count
    );
        v0=a; v1=b; v2=c; v3=d;
        load = 1; @(posedge clk); load = 0;
        // No extra @(posedge clk) — the first emission is live right now
        for (int k = 0; k < exp_count; k++) begin
            #1;
            if (out_valid !== 1'b1) begin
                $display("FAIL case (%0d,%0d,%0d,%0d) k=%0d: expected valid", a,b,c,d,k);
                errors++;
                return;
            end
            $display("  emit idx=%0d val=%0d", out_idx, out_val);
            @(posedge clk);
        end
        wait (done);
        tests++;
        $display("PASS: (%0d,%0d,%0d,%0d) -> %0d non-zeros", a,b,c,d, exp_count);
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        // all zeros → 0 non-zeros
        v0=0; v1=0; v2=0; v3=0;
        load=1; @(posedge clk); load=0;
        wait (done);
        tests++; $display("PASS: all zeros -> 0 non-zeros");

        run_case(16'sd5,  16'sd3,  16'sd2,  16'sd1,  4);
        run_case(16'sd0,  16'sd0,  16'sd7,  16'sd0,  1);
        run_case(16'sd4,  16'sd0,  16'sd0,  16'sd9,  2);
        run_case(16'sd0, -16'sd5,  16'sd0,  16'sd3,  2);
        run_case(16'sd1,  16'sd2,  16'sd3,  16'sd0,  3);

        if (errors == 0) $display("TESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("TESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule