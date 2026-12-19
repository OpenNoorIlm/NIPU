`timescale 1ns/1ps
module net_dbg;
    logic clk = 0, rst_n = 0, start = 0;
    logic [15:0] cfg = 0;
    logic host_we = 0, host_sel = 0;
    logic [3:0] host_addr = 0;
    logic [15:0] host_wdata = 0;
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

    task automatic wr(input logic sel, input [3:0] ad, input [15:0] d);
        @(posedge clk); host_sel = sel; host_addr = ad; host_wdata = d; host_we = 1;
        @(posedge clk); host_we = 0;
    endtask

    integer i, beats, run;
    logic stop;
    initial begin
        repeat (5) @(posedge clk);
        #1 rst_n = 1;
        for (run = 0; run < 2; run++) begin
            for (i = 0; i < 16; i++) wr(1'b0, i[3:0], 16'd1);   // A = ones
            for (i = 0; i < 16; i++) wr(1'b1, i[3:0], i + 1);   // B = 1..16
            @(posedge clk); start = 1; @(posedge clk); start = 0;
            stop = 0; beats = 0;
            while (beats < 800 && !stop) begin
                @(posedge clk);
                if (dut.ce)
                    $display("run%0d ce: state=%0d done=%b pend=%b val=%0d idx=%0d acc0=%0d acc5=%0d",
                             run, dut.state, done, dut.COMP[0].comp.pending,
                             dut.comp_val[0], dut.comp_idx[0], dut.c_reg[0], dut.c_reg[5]);
                if (done) begin
                    $display("run%0d DONE acc0=%0d acc5=%0d", run, dut.c_reg[0], dut.c_reg[5]);
                    stop = 1;
                end
                beats = beats + 1;
            end
        end
        $finish;
    end
endmodule
