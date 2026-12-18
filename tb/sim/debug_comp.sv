`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// debug_comp
//   Waveform/debug harness for compressor4.  It loads a fixed vector
//   (1,2,3,4) once, then prints the internal `pending` state, the output
//   valid/index/value and `done` on every clock for the first 40 cycles.
//   There is no self-checking; it exists to eyeball the compression pipeline.
// ---------------------------------------------------------------------------
module debug_comp;
    logic clk = 0, rst_n = 0, load = 0, ce = 1; // clock, reset, load, clock-enable
    logic signed [15:0] v0,v1,v2,v3;  // 4 parallel input values
    logic signed [15:0] out_val;      // compressed output value
    logic [1:0] out_idx;              // compressed output index
    logic out_valid, done;           // output strobe / done flag
    compressor4 dut (.*);            // DUT with implicit connections
    always #5 clk = ~clk;             // 10 ns clock period
    initial begin
        v0=1; v1=2; v2=3; v3=4;       // drive a simple increasing vector
        #20 rst_n=1;                 // release reset
        @(posedge clk);              // align to clock
        load=1;                      // request a load...
        @(posedge clk);
        load=0;                      // ...for exactly one cycle
    end
    int n;                           // cycle counter for the trace
    always @(posedge clk) begin
        n++;
        // Print the DUT state for the first 40 cycles (peek inside `dut`).
        if (n<40) $display("t=%0t load=%b pending=%b valid=%b idx=%d val=%0d done=%b", $time, load, dut.pending, out_valid, out_idx, out_val, done);
    end
endmodule
