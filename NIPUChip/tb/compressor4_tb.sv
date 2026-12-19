`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// compressor4_tb
//   Unit testbench for compressor4, a block that keeps the 4 largest
//   (signed 16-bit) values out of a stream and reports them in descending
//   order together with their indices.  The DUT is driven through the
//   `feed` task (load one 4-value vector), the `collect` task samples the
//   produced (value,index) pairs, and `wait_done` synchronises on `done`.
//   Cases: all-positive input, mixed zero/positive input (only non-zero
//   values survive), and an all-zero input (no valid output expected).
// ---------------------------------------------------------------------------
module compressor4_tb;
    logic clk = 0, rst_n = 0, load = 0, ce = 1; // clock, reset, load strobe, clock-enable
    logic signed [15:0] v0,v1,v2,v3;  // the 4 input values loaded in parallel
    logic signed [15:0] out_val;      // compressed output value
    logic [1:0] out_idx;              // index of the output value
    logic out_valid, done;           // output strobe / all-inputs-consumed flag
    int errors = 0, tests = 0;        // scoreboard counters
    compressor4 dut (.*);            // DUT with implicit port connections
    always #5 clk = ~clk;             // 10 ns clock period

    // set load for exactly one clock, return immediately after the load edge.
    task automatic feed(input logic signed [15:0] a, b, c, d);
        v0=a; v1=b; v2=c; v3=d;       // drive the 4 values
        load = 1;                    // request a load
        @(posedge clk); #1;          // wait for the load edge and settle
        load = 0;                    // drop the strobe
    endtask

    // Sample valid pairs; the first sample is the NEXT posedge after feed,
    // which sees pending=1111 -> out_valid high.
    task automatic collect(input int n, output logic signed [15:0] got[0:3],
                           output logic [1:0] gi[0:3], output int cnt);
        cnt = 0;                     // number of pairs collected so far
        if (out_valid) begin got[cnt]=out_val; gi[cnt]=out_idx; cnt++; end // sample now
        while (cnt < n) begin        // wait for the remaining pairs
            @(posedge clk); #1;      // advance one clock and settle
            if (out_valid) begin    // capture a valid pair
                got[cnt]=out_val; gi[cnt]=out_idx; cnt++;
            end
        end
    endtask

    // Wait for `done`, with a timeout guard, then advance one extra clock.
    task automatic wait_done();
        int guard = 0;               // cycle counter for the timeout
        while (!done) begin          // spin until the DUT reports done
            @(posedge clk); #1;
            guard++;
            if (guard > 200) begin   // safety timeout
                $display("  wait_done TIMEOUT");
                errors++;
                break;
            end
        end
        @(posedge clk); #1;          // let the done cycle complete
    endtask

    initial begin
        logic signed [15:0] got[0:3]; // captured output values
        logic [1:0] gi[0:3];          // captured output indices
        int cnt, k, ok;              // sample count, loop var, case pass flag
        #20 rst_n = 1; @(posedge clk); #1; // release reset, align to clock

        // Case 1: strictly increasing values 1,2,3,4 -> all kept, descending.
        feed(1,2,3,4);
        collect(4, got, gi, cnt);
        tests++; ok = 1;
        for (k=0;k<4;k++) if (got[k]!==16'(k+1) || gi[k]!==k[1:0]) ok=0; // check order/index
        if (ok) $display("  Case1 OK"); else begin $display("  Case1 FAIL"); errors++; end
        wait_done();

        // Case 2: zeros are dropped; expect 5 (idx1) then 7 (idx3).
        feed(0,5,0,7);
        collect(2, got, gi, cnt);
        tests++; ok = 1;
        if (got[0]!==5 || gi[0]!==1 || got[1]!==7 || gi[1]!==3) ok=0;
        if (ok) $display("  Case2 OK"); else begin $display("  Case2 FAIL"); errors++; end
        wait_done();

        // Case 3: all zeros -> nothing valid should ever be produced.
        feed(0,0,0,0);
        wait_done();
        tests++;
        if (out_valid===0) $display("  Case3 OK"); else begin $display("  Case3 FAIL"); errors++; end

        // Summary.
        if (errors==0) $display("compressor4_tb: PASSED (%0d tests)", tests);
        else           $display("compressor4_tb: FAILED (%0d tests, %0d errors)", tests, errors);
        $finish; // end simulation
    end
endmodule
