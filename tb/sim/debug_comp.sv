`timescale 1ns/1ps
module debug_comp;
    logic clk = 0, rst_n = 0, load = 0, ce = 1;
    logic signed [15:0] v0,v1,v2,v3;
    logic signed [15:0] out_val;
    logic [1:0] out_idx;
    logic out_valid, done;
    compressor4 dut (.*);
    always #5 clk = ~clk;
    initial begin
        v0=1; v1=2; v2=3; v3=4;
        #20 rst_n=1;
        @(posedge clk);
        load=1;
        @(posedge clk);
        load=0;
    end
    int n;
    always @(posedge clk) begin
        n++;
        if (n<40) $display("t=%0t load=%b pending=%b valid=%b idx=%d val=%0d done=%b", $time, load, dut.pending, out_valid, out_idx, out_val, done);
    end
endmodule
