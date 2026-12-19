`timescale 1ns/1ps
// sbm_bank_tb - row-buffer hit/miss behaviour across banks.
module sbm_bank_tb;
    localparam int NBANKS = 4, ROW_BITS = 16, BANK_BITS = 2;
    logic clk = 0, rst_n = 0, req_valid = 0;
    logic [BANK_BITS-1:0] req_bank = 0;
    logic [ROW_BITS-1:0] req_row = 0;
    logic hit, activate;
    logic [15:0] stat_hits, stat_misses, stat_activates;

    sbm_bank #(.NBANKS(NBANKS), .ROW_BITS(ROW_BITS)) dut (.*);
    always #5 clk = ~clk;

    task automatic req(input int bank, input int row, input bit exp_hit);
        @(negedge clk);
        req_bank = bank[BANK_BITS-1:0]; req_row = row[ROW_BITS-1:0]; req_valid = 1;
        #1;
        if (hit !== exp_hit) $display("FAIL: bank %0d row %0d hit=%b want %b", bank, row, hit, exp_hit);
        @(posedge clk);          // DUT samples the request
        @(negedge clk); req_valid = 0;
    endtask

    initial begin
        repeat (3) @(posedge clk); rst_n = 1; @(posedge clk);
        req(0, 5, 0);      // miss -> activate
        req(0, 5, 1);      // hit
        req(1, 7, 0);      // miss
        req(0, 6, 0);      // miss (row change)
        req(0, 6, 1);      // hit
        @(posedge clk); #1;
        if (stat_hits == 2 && stat_misses == 3 && stat_activates == 3)
            $display("PASS: hits=%0d misses=%0d activates=%0d", stat_hits, stat_misses, stat_activates);
        else
            $display("FAILED: hits=%0d misses=%0d activates=%0d (want 2/3/3)", stat_hits, stat_misses, stat_activates);
        $finish;
    end
endmodule
