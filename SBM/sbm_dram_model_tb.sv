`timescale 1ns/1ps
// sbm_dram_model_tb - row open, write/read back, row switch, error on no row.
module sbm_dram_model_tb;
    localparam int NBANKS = 4, ROW_BITS = 8, COL_BITS = 6, WORD = 16, BANK_BITS = 2;
    logic clk = 0, rst_n = 0;
    logic act = 0, rd = 0, wr = 0;
    logic [BANK_BITS-1:0] act_bank = 0, bank = 0;
    logic [ROW_BITS-1:0] act_row = 0;
    logic [COL_BITS-1:0] col = 0;
    logic [WORD-1:0] wdata = 0, rdata;
    logic rdata_valid, row_open_err;

    sbm_dram_model #(.NBANKS(NBANKS), .ROW_BITS(ROW_BITS), .COL_BITS(COL_BITS), .WORD(WORD)) dut (.*);
    always #5 clk = ~clk;

    int errors = 0;
    task automatic do_act(input int b, input int r);
        @(negedge clk); act = 1; act_bank = b[BANK_BITS-1:0]; act_row = r[ROW_BITS-1:0];
        @(negedge clk); act = 0;
    endtask
    task automatic do_wr(input int b, input int c, input logic [15:0] d);
        @(negedge clk); wr = 1; bank = b[BANK_BITS-1:0]; col = c[COL_BITS-1:0]; wdata = d;
        @(negedge clk); wr = 0;
    endtask
    task automatic do_rd(input int b, input int c, output logic [15:0] d);
        @(negedge clk); rd = 1; bank = b[BANK_BITS-1:0]; col = c[COL_BITS-1:0];
        @(posedge clk); #1; d = rdata;
        @(negedge clk); rd = 0;
    endtask

    logic [15:0] v;
    initial begin
        repeat (3) @(posedge clk); rst_n = 1; @(posedge clk);
        do_act(0, 3);
        do_wr(0, 5, 16'h1234);
        do_rd(0, 5, v);
        if (v !== 16'h1234) begin $display("FAIL: read %h want 1234", v); errors++; end
        do_act(0, 4);
        do_rd(0, 5, v);
        if (v === 16'h1234) begin $display("FAIL: row switch kept the old data"); errors++; end
        do_rd(1, 0, v);
        if (!row_open_err) begin $display("FAIL: no error on an unopened row"); errors++; end
        if (errors == 0) $display("PASS: DRAM model row buffer and error detection correct");
        else             $display("FAILED: %0d errors", errors);
        $finish;
    end
endmodule
