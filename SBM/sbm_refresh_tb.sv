`timescale 1ns/1ps
// sbm_refresh_tb - refresh period, blocking window and serve gating.
module sbm_refresh_tb;
    localparam int TREFI = 5, TRFC = 3;
    logic clk = 0, rst_n = 0;
    logic refresh_req, can_serve;

    sbm_refresh #(.TREFI(TREFI), .TRFC(TRFC)) dut (.*);
    always #5 clk = ~clk;

    int refreshes = 0, errors = 0, blocked = 0;
    always @(posedge clk) if (rst_n) begin
        if (refresh_req) refreshes++;
        if (!can_serve) blocked++;
    end

    initial begin
        repeat (3) @(posedge clk);
        rst_n = 1;
        repeat (50) @(posedge clk);
        // one refresh every TREFI+TRFC cycles: 50 / 8 -> 6 refreshes
        if (refreshes !== 6) begin $display("FAIL: %0d refreshes (want 6)", refreshes); errors++; end
        if (blocked == 0)   begin $display("FAIL: can_serve never blocked"); errors++; end
        if (errors == 0) $display("PASS: %0d refreshes, %0d blocked cycles", refreshes, blocked);
        else             $display("FAILED: %0d errors", errors);
        $finish;
    end
endmodule
