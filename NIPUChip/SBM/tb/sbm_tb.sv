`timescale 1ns/1ps
module sbm_tb;
    logic clk = 0, rst_n = 0, cmd_we = 0;
    logic [3:0] cmd_addr = 0;
    logic [15:0] cmd_data = 0;
    logic dma_start, dma_done = 0, clear_out, busy;
    logic [26:0] dma_src;
    logic [15:0] cfg_out;
    logic [7:0] status;
    logic [15:0] stat_jobs; logic [31:0] stat_cycles, stat_words;
    logic [15:0] cache_hits, cache_misses;

    sbm_ctrl dut (.*);
    always #5 clk = ~clk;

    task automatic wr(input logic [3:0] a, input logic [15:0] d);
        @(posedge clk); cmd_addr = a; cmd_data = d; cmd_we = 1;
        @(posedge clk); cmd_we = 0;
    endtask

    initial begin
        repeat (3) @(posedge clk); rst_n = 1; @(posedge clk);
        wr(4'd0, 16'h0100);          // tile 0 base = 0x100
        wr(4'd4, 16'h0000);          // RUN_TILE tile 0
        @(posedge clk); #1;
        if (!dma_start || dma_src !== 27'h100) $display("FAIL: start=%b src=%h", dma_start, dma_src);
        else $display("PASS: dma started at %h", dma_src);
        @(posedge clk); dma_done = 1; @(posedge clk); dma_done = 0; @(posedge clk); #1;
        $display("busy after done = %b (want 0), jobs=%d words=%d cycles=%d", busy, stat_jobs, stat_words, stat_cycles);
        wr(4'd4, 16'h0000);          // RUN_TILE tile 0 again -> cache hit
        @(posedge clk); dma_done = 1; @(posedge clk); dma_done = 0; @(posedge clk); #1;
        $display("cache hits=%0d misses=%0d (want 1 and 1)", cache_hits, cache_misses);
        $finish;
    end
endmodule
