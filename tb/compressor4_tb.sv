`timescale 1ns/1ps
module compressor4_tb;
    logic clk = 0, rst_n = 0, load = 0, ce = 1;
    logic signed [15:0] v0,v1,v2,v3;
    logic signed [15:0] out_val;
    logic [1:0] out_idx;
    logic out_valid, done;
    int errors = 0, tests = 0;
    compressor4 dut (.*);
    always #5 clk = ~clk;

    // set load for exactly one clock, return immediately after the load edge.
    task automatic feed(input logic signed [15:0] a, b, c, d);
        v0=a; v1=b; v2=c; v3=d;
        load = 1;
        @(posedge clk); #1;
        load = 0;
    endtask

    // Sample valid pairs; the first sample is the NEXT posedge after feed,
    // which sees pending=1111 -> out_valid high.
    task automatic collect(input int n, output logic signed [15:0] got[0:3],
                           output logic [1:0] gi[0:3], output int cnt);
        cnt = 0;
        if (out_valid) begin got[cnt]=out_val; gi[cnt]=out_idx; cnt++; end
        while (cnt < n) begin
            @(posedge clk); #1;
            if (out_valid) begin
                got[cnt]=out_val; gi[cnt]=out_idx; cnt++;
            end
        end
    endtask

    task automatic wait_done();
        int guard = 0;
        while (!done) begin
            @(posedge clk); #1;
            guard++;
            if (guard > 200) begin
                $display("  wait_done TIMEOUT");
                errors++;
                break;
            end
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic signed [15:0] got[0:3];
        logic [1:0] gi[0:3];
        int cnt, k, ok;
        #20 rst_n = 1; @(posedge clk); #1;

        feed(1,2,3,4);
        collect(4, got, gi, cnt);
        tests++; ok = 1;
        for (k=0;k<4;k++) if (got[k]!==16'(k+1) || gi[k]!==k[1:0]) ok=0;
        if (ok) $display("  Case1 OK"); else begin $display("  Case1 FAIL"); errors++; end
        wait_done();

        feed(0,5,0,7);
        collect(2, got, gi, cnt);
        tests++; ok = 1;
        if (got[0]!==5 || gi[0]!==1 || got[1]!==7 || gi[1]!==3) ok=0;
        if (ok) $display("  Case2 OK"); else begin $display("  Case2 FAIL"); errors++; end
        wait_done();

        feed(0,0,0,0);
        wait_done();
        tests++;
        if (out_valid===0) $display("  Case3 OK"); else begin $display("  Case3 FAIL"); errors++; end

        if (errors==0) $display("compressor4_tb: PASSED (%0d tests)", tests);
        else           $display("compressor4_tb: FAILED (%0d tests, %0d errors)", tests, errors);
        $finish;
    end
endmodule
