`timescale 1ns/1ps
// uart_stream_tb - feed uart_rx a continuous stream of 8N1 bytes (no gaps,
// as the ESP32 bridge sends them) and check every received byte.
module uart_stream_tb;
    localparam CLK_FREQ  = 6_250_000;
    localparam BAUD      = 115_200;
    localparam BIT_NS    = 8681;          // true bit period (1/115200), receiver is 0.47% fast

    logic clk = 0, rst_n = 0, rx_pin = 1;
    logic [7:0] rx_data;
    logic rx_valid;

    uart_rx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD)) dut (
        .clk(clk), .rst_n(rst_n), .rx_pin(rx_pin), .rx_data(rx_data), .rx_valid(rx_valid));

    always #80 clk = ~clk;          // 6.25 MHz -> 160 ns period

    // the exact failing byte sequence: write 0xFFFF@0 followed by zero writes
    logic [7:0] stream [0:31];
    initial begin
        stream[0] = 8'hAA; stream[1] = 0; stream[2] = 0; stream[3] = 0; stream[4] = 0;
        stream[5] = 8'hFF; stream[6] = 8'hFF;
        stream[7] = 8'hAA; stream[8] = 0; stream[9] = 0; stream[10] = 0;
        stream[11] = 1; stream[12] = 0; stream[13] = 0;
        for (int k = 2; k < 6; k++) begin
            stream[k*7 - 7 + 7] = 8'hAA;  // filler (overwritten below)
        end
        // words 2..4: AA 00 00 00 nn 00 00
        for (int w = 2; w < 5; w++) begin
            stream[w*7]     = 8'hAA;
            stream[w*7 + 1] = 0;
            stream[w*7 + 2] = 0;
            stream[w*7 + 3] = 0;
            stream[w*7 + 4] = w;
            stream[w*7 + 5] = 0;
            stream[w*7 + 6] = 0;
        end
    end

    int got = 0, errors = 0;
    always @(posedge clk) if (rx_valid) begin
        if (rx_data !== stream[got]) begin
            $display("byte %0d: got %02h want %02h", got, rx_data, stream[got]);
            errors++;
        end
        got++;
    end

    task automatic send_byte(input logic [7:0] b);
        rx_pin = 0; #(BIT_NS);            // start
        for (int i = 0; i < 8; i++) begin rx_pin = b[i]; #(BIT_NS); end
        rx_pin = 1; #(BIT_NS);            // stop, next byte starts immediately
    endtask

    initial begin
        #200 rst_n = 1;
        #500;
        for (int k = 0; k < 32; k++) send_byte(stream[k]);
        #20000;
        $display("received %0d/32 bytes, %0d errors", got, errors);
        $finish;
    end
endmodule
