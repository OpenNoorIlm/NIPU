`timescale 1ns/1ps
// net_tb2 - drive the network MAC array with cases from net_cases.txt and
// compare every 32-bit accumulator against the integer reference.
module net_tb2;
    logic clk = 0, rst_n = 0;
    logic [15:0] cfg = 16'h0000;                  // int path, width 16
    logic host_we = 0, host_sel = 0;
    logic [3:0] host_addr = 0;
    logic [15:0] host_wdata = 0;
    logic start = 0;
    logic [511:0] c_mem;
    logic done;
    logic [15:0] dbg_a0, dbg_b0;
    logic [31:0] dbg_c0;

    network #(.USE_FLOAT(1'b0), .INT_EN(1'b1), .FLOAT_ROWS(0)) dut (
        .clk(clk), .rst_n(rst_n), .cfg(cfg),
        .host_we(host_we), .host_sel(host_sel), .host_addr(host_addr), .host_wdata(host_wdata),
        .start(start), .c_mem(c_mem), .done(done),
        .dbg_a0(dbg_a0), .dbg_b0(dbg_b0), .dbg_c0(dbg_c0));

    always #5 clk = ~clk;

    integer fd, i, k, ncases, errors, n;
    integer A[0:15], B[0:15], E[0:15];

    task automatic wr(input logic sel, input [3:0] ad, input [15:0] d);
        @(posedge clk); host_sel = sel; host_addr = ad; host_wdata = d; host_we = 1;
        @(posedge clk); host_we = 0;
    endtask

    initial begin
        fd = $fopen("/tmp/opencode/net_cases.txt", "r");
        if (fd == 0) begin $display("no cases"); $finish; end
        errors = 0;
        repeat (5) @(posedge clk);
        #1 rst_n = 1;                 // release between clock edges (no race)
        n = 0;
        k = $fscanf(fd, "%d\n", ncases);
        while (!$feof(fd) && n < ncases) begin
            for (i = 0; i < 16; i++) k = $fscanf(fd, "%d", A[i]);
            for (i = 0; i < 16; i++) k = $fscanf(fd, "%d", B[i]);
            for (i = 0; i < 16; i++) k = $fscanf(fd, "%d", E[i]);
            for (i = 0; i < 16; i++) wr(1'b0, i[3:0], A[i][15:0]);
            for (i = 0; i < 16; i++) wr(1'b1, i[3:0], B[i][15:0]);
            @(posedge clk); start = 1; @(posedge clk); start = 0;
            // the previous run's done may still be high: wait for it to clear,
            // then for the new one
            @(posedge clk); while (done) @(posedge clk);
            while (!done) @(posedge clk);
            for (i = 0; i < 16; i++)
                if ($signed(c_mem[i*32 +: 32]) !== E[i]) begin
                    $display("case %0d word %0d: got %0d want %0d", n, i, $signed(c_mem[i*32 +: 32]), E[i]);
                    errors++;
                end
            $display("case %0d finished", n);
            n++;
            @(posedge clk);
        end
        $display("ERRORS: %0d", errors);
        $finish;
    end
endmodule
