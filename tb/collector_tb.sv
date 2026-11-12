`timescale 1ns/1ps
import nipu_pkg::*;

module collector_tb;
    logic clk = 0, rst_n = 0;
    logic [7:0] rx_data = 0;
    logic       rx_valid = 0;
    logic       tx_start, tx_busy;
    logic [7:0] tx_data;

    int errors = 0, tests = 0;

    collector #(.ID(4'd0), .NGRID(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .uart_rx_data(rx_data), .uart_rx_valid(rx_valid),
        .uart_tx_start(tx_start), .uart_tx_data(tx_data),
        .uart_tx_busy(tx_busy)
    );

    always #5 clk = ~clk;

    task automatic send_byte(input logic [7:0] b);
        rx_data = b; rx_valid = 1;
        @(posedge clk); rx_valid = 0; @(posedge clk);
    endtask

    task automatic send_packet(input logic [31:0] addr, input logic [15:0] data);
        send_byte(8'hAA);
        send_byte(addr[31:24]); send_byte(addr[23:16]);
        send_byte(addr[15:8]);  send_byte(addr[7:0]);
        send_byte(data[15:8]);  send_byte(data[7:0]);
    endtask

    logic [2:0] busy_cnt;
    always_ff @(posedge clk) begin
        if (tx_start)           busy_cnt <= 3'd4;
        else if (busy_cnt != 0) busy_cnt <= busy_cnt - 3'd1;
    end
    always_comb tx_busy = (busy_cnt != 0);

    logic [7:0] tx_buf [0:511];
    int         tx_count;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) tx_count <= 0;
        else if (tx_start) begin
            tx_buf[tx_count] <= tx_data;
            tx_count <= tx_count + 1;
        end
    end

    logic [3:0]  en;
    logic [7:0]  eb, gb;
    logic [15:0] bval;

    task automatic check_word(input int w, input logic [31:0] expected);
        for (int nib = 0; nib < 8; nib++) begin
            en = (expected >> (4 * (7 - nib))) & 4'hF;
            eb = hex2ascii(en);
            gb = tx_buf[w * 10 + nib];
            if (gb !== eb) begin
                $display("  FAIL w%0d nib%0d: got %02h want %02h", w, nib, gb, eb);
                errors++;
                return;
            end
        end
        if (tx_buf[w*10 + 8] !== 8'h0D) begin $display("  FAIL w%0d CR", w); errors++; end
        if (tx_buf[w*10 + 9] !== 8'h0A) begin $display("  FAIL w%0d LF", w); errors++; end
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk);

        send_packet(make_addr(0, 0, 0, OP_CONFIG, 1'b0, 4'd0), 16'h0000);

        for (int i = 0; i < 16; i++)
            send_packet(make_addr(0, 0, 0, OP_LOAD, 1'b0, i[3:0]), i + 1);

        for (int i = 0; i < 16; i++) begin
            bval = (i % 5 == 0) ? 16'd1 : 16'd0;
            send_packet(make_addr(0, 0, 0, OP_LOAD, 1'b1, i[3:0]), bval);
        end

        send_packet(make_addr(0, 0, 0, OP_START, 1'b0, 4'd0), 16'h0000);

        repeat (3000) @(posedge clk);
        #1;

        tests++;
        if (tx_count < 160) begin
            $display("FAIL: %0d TX bytes (want 160)", tx_count);
            errors++;
        end else begin
            for (int w = 0; w < 16; w++)
                check_word(w, w + 1);
            if (errors == 0) $display("PASS: full C = A (1..16)");
        end

        if (errors == 0) $display("\nTESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("\nTESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule
