`timescale 1ns/1ps
import nipu_pkg::*;

module ic_tb;
    logic clk = 0, rst_n = 0;
    logic [7:0] rx_data = 0;
    logic rx_valid = 0;
    logic tx_start, tx_busy = 0;
    logic [7:0] tx_data;
    logic [31:0] down_addr;
    logic [15:0] down_data;
    logic down_valid, down_start;
    logic [511:0] up_c_mem = 512'h0000_0000_0000_0001;
    logic up_done = 0;

    int errors = 0, tests = 0;

    // Network IC at net=0, LEVEL=0 (parses UART bytes)
    ic #(.LEVEL(0), .ID(4'd0)) dut (
        .clk(clk), .rst_n(rst_n),
        .rx_data(rx_data), .rx_valid(rx_valid),
        .tx_start(tx_start), .tx_data(tx_data), .tx_busy(tx_busy),
        .pkt_in_valid(1'b0), .pkt_in_addr(32'd0), .pkt_in_data(16'd0),
        .down_addr(down_addr), .down_data(down_data),
        .down_valid(down_valid), .down_start(down_start),
        .up_c_mem(up_c_mem), .up_done(up_done)
    );

    always #5 clk = ~clk;

    task automatic send_byte(input logic [7:0] b);
        rx_data = b; rx_valid = 1;
        @(posedge clk); rx_valid = 0; @(posedge clk);
    endtask

    task automatic send_packet(input logic [31:0] addr, input logic [15:0] data);
        send_byte(8'hAA);
        send_byte(addr[31:24]);
        send_byte(addr[23:16]);
        send_byte(addr[15:8]);
        send_byte(addr[7:0]);
        send_byte(data[15:8]);
        send_byte(data[7:0]);
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        // Test 1: LOAD A[5] with data 0xBEEF
        send_packet(make_addr(0,0,0, OP_LOAD, 1'b0, 4'd5), 16'hBEEF);
        #1;
        tests++;
        if (!down_valid || down_addr !== 32'h00000005 || down_data !== 16'hBEEF) begin
            $display("FAIL LOAD: valid=%b addr=%h data=%h",
                     down_valid, down_addr, down_data);
            errors++;
        end else $display("PASS LOAD A[5]=0xBEEF");

        // Test 2: LOAD B[10] with data 0x1234
        send_packet(make_addr(0,0,0, OP_LOAD, 1'b1, 4'd10), 16'h1234);
        #1;
        tests++;
        if (!down_valid || down_addr !== 32'h0000002A || down_data !== 16'h1234) begin
            $display("FAIL LOAD B: valid=%b addr=%h data=%h",
                     down_valid, down_addr, down_data);
            errors++;
        end else $display("PASS LOAD B[10]=0x1234 (addr=0x2A)");

        // Test 3: Mismatch — net=1 should be ignored by net=0 IC
        send_packet(make_addr(1,0,0, OP_LOAD, 1'b0, 4'd0), 16'hAAAA);
        #1;
        tests++;
        if (down_valid) begin
            $display("FAIL mismatch: net=0 accepted packet for net=1");
            errors++;
        end else $display("PASS mismatch ignored");

        // Test 4: START broadcast. down_start pulses.
        send_packet(make_addr(0,0,0, OP_START, 1'b0, 4'd0), 16'h0000);
        #1;
        tests++;
        if (!down_start) begin
            $display("FAIL START: down_start never asserted");
            errors++;
        end else $display("PASS START broadcast");

        // Test 5: TX start after up_done
        @(posedge clk); up_done = 1;   // FSM in EXECUTE, sees up_done next edge
        @(posedge clk); up_done = 0;   // FSM: EXECUTE -> TX_SETUP
        @(posedge clk);                // FSM: TX_SETUP -> TX_WAIT, sets tx_start=1
        #1;
        tests++;
        if (tx_start !== 1'b1) begin
            $display("FAIL TX: tx_start=%b (want 1)", tx_start);
            errors++;
        end else $display("PASS TX started (tx_start=1)");

        if (errors == 0) $display("\nTESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("\nTESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule