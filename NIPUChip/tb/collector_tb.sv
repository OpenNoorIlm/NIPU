`timescale 1ns/1ps
import nipu_pkg::*;

// ---------------------------------------------------------------------------
// collector_tb
//   Unit testbench for the collector block (ID = 0, NGRID = 1).
//   Drives the collector's UART RX port with raw packet bytes
//   (0xAA sync, 32-bit address, 16-bit data), emulates the UART TX side
//   (busy handshake and byte capture), and issues CONFIG, LOAD A, LOAD B
//   and START commands.  It then checks that the collector streams the
//   result matrix C back as ASCII hex words terminated by CR/LF.
//   Expected result: C = A with A[i] = i + 1 (16 words of 10 bytes each).
// ---------------------------------------------------------------------------
module collector_tb;
    logic clk = 0, rst_n = 0;        // clock and active-low reset
    logic [7:0] rx_data = 0;         // byte presented to the DUT UART RX
    logic       rx_valid = 0;        // UART RX byte-valid strobe
    logic       tx_start, tx_busy;   // DUT TX start pulse / UART busy status
    logic [7:0] tx_data;             // byte driven by the DUT UART TX

    int errors = 0, tests = 0;       // scoreboard counters

    // DUT: collector with ID 0 in a single-grid network
    collector #(.ID(4'd0), .NGRID(1)) dut (
        .clk(clk), .rst_n(rst_n),                        // clock / reset
        .uart_rx_data(rx_data), .uart_rx_valid(rx_valid), // stimulus into UART RX
        .uart_tx_start(tx_start), .uart_tx_data(tx_data), // DUT UART TX request/data
        .uart_tx_busy(tx_busy)                            // busy feedback to the DUT
    );

    always #5 clk = ~clk;            // 10 ns clock period

    // Drive one byte into the UART RX port for exactly one clock, then idle.
    task automatic send_byte(input logic [7:0] b);
        rx_data = b; rx_valid = 1;   // present the byte and assert valid
        @(posedge clk); rx_valid = 0; @(posedge clk); // consume, then deassert
    endtask

    // Send a full collector packet: sync 0xAA, 32-bit addr, 16-bit data.
    task automatic send_packet(input logic [31:0] addr, input logic [15:0] data);
        send_byte(8'hAA);           // packet sync marker
        send_byte(addr[31:24]); send_byte(addr[23:16]); // address, MSB first
        send_byte(addr[15:8]);  send_byte(addr[7:0]);   // address, LSB half
        send_byte(data[15:8]);  send_byte(data[7:0]);   // payload, MSB first
    endtask

    // Simple UART TX busy model: hold busy for 4 clocks after each start.
    logic [2:0] busy_cnt;
    always_ff @(posedge clk) begin
        if (tx_start)           busy_cnt <= 3'd4;            // start -> 4-cycle busy
        else if (busy_cnt != 0) busy_cnt <= busy_cnt - 3'd1;  // count down
    end
    always_comb tx_busy = (busy_cnt != 0); // busy while the counter is non-zero

    // Capture every byte the DUT transmits for later scoreboarding.
    logic [7:0] tx_buf [0:511];      // captured TX bytes
    int         tx_count;           // number of captured bytes
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) tx_count <= 0;   // reset the capture pointer
        else if (tx_start) begin    // a new byte is being transmitted
            tx_buf[tx_count] <= tx_data; // store it
            tx_count <= tx_count + 1;   // advance the pointer
        end
    end

    logic [3:0]  en;                // nibble being converted
    logic [7:0]  eb, gb;            // expected / got ASCII byte
    logic [15:0] bval;              // B operand value for the B-load loop

    // Check one 32-bit result word: 8 hex digits + CR + LF at offset w*10.
    task automatic check_word(input int w, input logic [31:0] expected);
        for (int nib = 0; nib < 8; nib++) begin
            en = (expected >> (4 * (7 - nib))) & 4'hF; // extract nibble, MSB first
            eb = hex2ascii(en);                       // expected ASCII char
            gb = tx_buf[w * 10 + nib];                // captured ASCII char
            if (gb !== eb) begin                     // mismatch -> report and stop
                $display("  FAIL w%0d nib%0d: got %02h want %02h", w, nib, gb, eb);
                errors++;
                return;
            end
        end
        // Each word must be terminated by CR then LF.
        if (tx_buf[w*10 + 8] !== 8'h0D) begin $display("  FAIL w%0d CR", w); errors++; end
        if (tx_buf[w*10 + 9] !== 8'h0A) begin $display("  FAIL w%0d LF", w); errors++; end
    endtask

    initial begin
        #20 rst_n = 1; @(posedge clk); // release reset after 20 ns, align to clock

        // Configure the collector (single grid, nothing to program here).
        send_packet(make_addr(0, 0, 0, OP_CONFIG, 1'b0, 4'd0), 16'h0000);

        // Load A[0..15] with 1..16.
        for (int i = 0; i < 16; i++)
            send_packet(make_addr(0, 0, 0, OP_LOAD, 1'b0, i[3:0]), i + 1);

        // Load B[0..15]: 1 on every 5th element, 0 elsewhere.
        for (int i = 0; i < 16; i++) begin
            bval = (i % 5 == 0) ? 16'd1 : 16'd0;
            send_packet(make_addr(0, 0, 0, OP_LOAD, 1'b1, i[3:0]), bval);
        end

        // Kick off the computation.
        send_packet(make_addr(0, 0, 0, OP_START, 1'b0, 4'd0), 16'h0000);

        // Give the collector plenty of time to finish and stream C back.
        repeat (3000) @(posedge clk);
        #1;                             // settle after the last edge

        tests++;
        if (tx_count < 160) begin       // need 16 words * 10 bytes
            $display("FAIL: %0d TX bytes (want 160)", tx_count);
            errors++;
        end else begin
            for (int w = 0; w < 16; w++) // C should equal A = 1..16
                check_word(w, w + 1);
            if (errors == 0) $display("PASS: full C = A (1..16)");
        end

        // Final summary.
        if (errors == 0) $display("\nTESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("\nTESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;                        // end the simulation
    end
endmodule
