`timescale 1ns/1ps
module uart_rx_tb;
    logic clk = 0, rst_n = 0, rx_pin = 1;
    logic [7:0] rx_data;
    logic rx_valid;

    uart_rx #(.CLK_FREQ(100_000_000), .BAUD_RATE(115_200)) dut (
        .clk(clk), .rst_n(rst_n), .rx_pin(rx_pin),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    always #5 clk = ~clk;

    localparam BIT_NS = 8680;

    task automatic send_byte(input logic [7:0] b);
        rx_pin = 0;  #(BIT_NS);
        for (int i = 0; i < 8; i++) begin
            rx_pin = b[i];  #(BIT_NS);
        end
        rx_pin = 1;  #(BIT_NS);
    endtask

    int errors = 0, tests = 0, pulses = 0;

    always @(posedge clk) if (rx_valid) pulses++;

    task automatic check_byte(input logic [7:0] b);
        int p_before;
        p_before = pulses;
        send_byte(b);
        repeat (100) @(posedge clk);   // 1us margin
        tests++;
        if (pulses == p_before) begin
            $display("FAIL: sent %02h, no rx_valid pulse (rx_data=%02h)", b, rx_data);
            errors++;
        end else if (rx_data !== b) begin
            $display("FAIL: sent %02h got %02h", b, rx_data);
            errors++;
        end else
            $display("PASS: rx_data=%02h (pulse #%0d)", rx_data, pulses);
    endtask

    initial begin
        #200 rst_n = 1;
        #1000;
        check_byte(8'hAA);
        check_byte(8'h00);
        check_byte(8'h55);
        check_byte(8'hFF);
        if (errors == 0) $display("UART RX PASS: %0d/%0d", tests, tests);
        else             $display("UART RX FAIL: %0d/%0d", tests-errors, tests);
        $finish;
    end
endmodule
