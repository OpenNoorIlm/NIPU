`timescale 1ns/1ps
// sbm_sched_tb - activate on row miss, direct access on row hit, refresh hold.
module sbm_sched_tb;
    localparam int NBANKS = 4, ROW_BITS = 16, BANK_BITS = 2;
    logic clk = 0, rst_n = 0, req_valid = 0, req_write = 0, can_serve = 1;
    logic [BANK_BITS-1:0] req_bank = 0;
    logic [ROW_BITS-1:0] req_row = 0;
    logic issue_activate, issue_valid, issue_write, ready;
    logic [15:0] stat_hits, stat_misses;

    sbm_sched #(.NBANKS(NBANKS), .ROW_BITS(ROW_BITS)) dut (.*);
    always #5 clk = ~clk;

    int acts = 0, issues = 0, readies = 0;
    always @(posedge clk) begin
        if (issue_activate) acts++;
        if (issue_valid) issues++;
        if (ready) readies++;
    end

    task automatic req(input int bank, input int row, input int cycles);
        @(negedge clk); req_bank = bank[BANK_BITS-1:0]; req_row = row; req_valid = 1;
        repeat (cycles) @(negedge clk);
        req_valid = 0; @(negedge clk);
    endtask

    int errors = 0;
    initial begin
        repeat (3) @(posedge clk); rst_n = 1; @(posedge clk);

        // row miss: activate then issue
        acts = 0; issues = 0; req(0, 5, 4);
        if (acts !== 1 || issues !== 1) begin $display("FAIL miss: acts=%0d issues=%0d", acts, issues); errors++; end

        // row hit: issue only
        acts = 0; issues = 0; req(0, 5, 3);
        if (acts !== 0 || issues !== 1) begin $display("FAIL hit: acts=%0d issues=%0d", acts, issues); errors++; end

        // another bank miss
        acts = 0; issues = 0; req(1, 2, 4);
        if (acts !== 1 || issues !== 1) begin $display("FAIL bank1: acts=%0d issues=%0d", acts, issues); errors++; end

        // refresh blocks servicing
        can_serve = 0; acts = 0; issues = 0; req(0, 6, 4);
        if (acts !== 0 || issues !== 0) begin $display("FAIL refresh hold: acts=%0d issues=%0d", acts, issues); errors++; end
        can_serve = 1; req(0, 6, 4);
        if (acts !== 1 || issues !== 1) begin $display("FAIL after refresh: acts=%0d issues=%0d", acts, issues); errors++; end

        if (errors == 0) $display("PASS: scheduler activate/hit/refresh behaviour correct");
        else             $display("FAILED: %0d errors", errors);
        $finish;
    end
endmodule
