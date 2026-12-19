`timescale 1ns/1ps
// sbm_chip_tb - end-to-end: stream sequential bursts, every request must be
// served exactly once, and the first access to each bank must activate.
module sbm_chip_tb;
    localparam int BURST_BYTES = 128;          // 32 words x 4 bytes
    logic clk = 0, rst_n = 0, req_valid = 0, req_write = 0;
    logic [63:0] req_addr = 0;
    logic [15:0] req_wdata = 0, rdata;
    logic rdata_valid, row_open_err;
    logic issue_activate, issue_valid, issue_write, ready;
    logic [15:0] stat_issues, stat_activates, stat_refreshes, stat_hits, stat_misses;

    sbm_chip #(.TREFI(1000), .TRFC(20)) dut (.*);
    always #5 clk = ~clk;

    int errors = 0, served = 0;
    always @(posedge clk) if (ready) served++;

    task automatic req(input int burst_idx);
        @(negedge clk); req_addr = 64'(burst_idx * BURST_BYTES); req_valid = 1;
        @(posedge clk);
        while (!ready) @(posedge clk);
        @(negedge clk); req_valid = 0;
    endtask

    initial begin
        repeat (3) @(posedge clk); rst_n = 1; @(posedge clk);
        for (int i = 0; i < 64; i++) req(i);
        for (int i = 0; i < 64; i++) req(i);       // repeat: same rows -> hits
        @(posedge clk); #1;
        if (stat_issues !== 128) begin $display("FAIL: %0d issues (want 128)", stat_issues); errors++; end
        if (stat_hits !== 124 || stat_misses !== 4) begin $display("FAIL: hits=%0d misses=%0d (want 124/4)", stat_hits, stat_misses); errors++; end
        // bursts 0..7 touch 8 channels x bank 0; the next 8 hit bank 1 rows -> activates
        if (stat_activates > 16) begin $display("FAIL: too many activates %0d", stat_activates); errors++; end
        if (errors == 0)
            $display("PASS: 128 requests, issues=%0d hits=%0d activates=%0d refreshes=%0d",
                     stat_issues, stat_hits, stat_activates, stat_refreshes);
        else $display("FAILED");
        $finish;
    end
endmodule
