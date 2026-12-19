`timescale 1ns/1ps
// ---------------------------------------------------------------------------
// uart_rx_tb
//   Unit testbench for uart_rx with CLK_FREQ = 100 MHz and BAUD = 115200
//   (~8680 ns per bit).  `send_byte` bit-bangs a standard 8N1 frame
//   (start bit, 8 data bits LSB first, stop bit) on rx_pin.  `check_byte`
//   sends a byte, waits, then verifies that exactly one rx_valid pulse
//   occurred and that rx_data matches.  Vectors: AA, 00, 55, FF.
// ---------------------------------------------------------------------------
module uart_rx_tb;
    logic clk = 0, rst_n = 0, rx_pin = 1; // clock, reset, idle-high RX line
    logic [7:0] rx_data;                 // received byte
    logic rx_valid;                     // received-byte strobe

    // DUT instance: 100 MHz clock, 115200 baud.
    uart_rx #(.CLK_FREQ(100_000_000), .BAUD_RATE(115_200)) dut (
        .clk(clk), .rst_n(rst_n), .rx_pin(rx_pin), // inputs
        .rx_data(rx_data), .rx_valid(rx_valid)     // outputs
    );

    always #5 clk = ~clk;                 // 10 ns clock period

    localparam BIT_NS = 8680;             // bit period in ns (1/115200 s)

    // Bit-bang one 8N1 UART frame on rx_pin.
    task automatic send_byte(input logic [7:0] b);
        rx_pin = 0;  #(BIT_NS);           // start bit (low)
        for (int i = 0; i < 8; i++) begin
            rx_pin = b[i];  #(BIT_NS);    // data bits, LSB first
        end
        rx_pin = 1;  #(BIT_NS);           // stop bit (high)
    endtask

    int errors = 0, tests = 0, pulses = 0; // counters incl. rx_valid pulses

    // Count every rx_valid pulse so a byte can be matched to one pulse.
    always @(posedge clk) if (rx_valid) pulses++;

    // Send one byte and check it was received exactly once and correctly.
    task automatic check_byte(input logic [7:0] b);
        int p_before;
        p_before = pulses;               // snapshot the pulse count
        send_byte(b);                    // drive the frame
        repeat (100) @(posedge clk);   // 1us margin
        tests++;
        if (pulses == p_before) begin     // no new pulse -> nothing received
            $display("FAIL: sent %02h, no rx_valid pulse (rx_data=%02h)", b, rx_data);
            errors++;
        end else if (rx_data !== b) begin // pulse seen but wrong value
            $display("FAIL: sent %02h got %02h", b, rx_data);
            errors++;
        end else
            $display("PASS: rx_data=%02h (pulse #%0d)", rx_data, pulses);
    endtask

    initial begin
        #200 rst_n = 1;                  // hold reset for 200 ns
        #1000;                           // let things settle
        check_byte(8'hAA);               // alternating pattern
        check_byte(8'h00);               // all zeros
        check_byte(8'h55);               // alternating, opposite phase
        check_byte(8'hFF);               // all ones
        // Summary.
        if (errors == 0) $display("UART RX PASS: %0d/%0d", tests, tests);
        else             $display("UART RX FAIL: %0d/%0d", tests-errors, tests);
        $finish;                         // end simulation
    end
endmodule
