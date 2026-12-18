`timescale 1ns/1ps
import nipu_pkg::*;

// ---------------------------------------------------------------------------
// network_tb
//   Integration testbench for the `network` top level (collector + grid).
//   It sends UART packets on uart_rx_data/uart_rx_valid, watches internal
//   grid write signals through hierarchical references (dut.c0.g0.*), and
//   ties uart_tx_busy low to emulate an always-ready transmitter.
//   Test 1 configures the grid for float mode; Test 2 routes a BF16 value
//   (1.0 = 0x3F80) to A0 and checks that it lands on the grid write bus.
// ---------------------------------------------------------------------------
module network_tb;
    logic clk = 0, rst_n = 0;        // clock and active-low reset
    logic [7:0] uart_rx_data = 0;    // UART RX byte into the DUT
    logic uart_rx_valid = 0;         // UART RX valid strobe
    logic uart_tx_start;            // DUT TX start (unused)
    logic [7:0] uart_tx_data;       // DUT TX byte (unused)
    logic uart_tx_busy = 0;         // tie TX busy low (always ready)

    int errors = 0, tests = 0;       // scoreboard counters
    
    network dut (.*);               // DUT with implicit connections
    always #5 clk = ~clk;            // 10 ns clock period

    // Sticky flags to catch 1-cycle pulses
    logic caught_we = 0, caught_sel = 0;   // captured write-enable / select
    logic [3:0] caught_addr = 0;           // captured grid address
    logic [15:0] caught_data = 0;          // captured grid write data

    // Latch the first grid write pulse seen, since it lasts one cycle.
    always @(posedge clk) begin
        if (dut.c0.g0.grid_we) begin         // grid write strobe asserted
            caught_we <= 1;                 // remember that a write happened
            caught_sel <= dut.c0.g0.grid_sel;      // capture bank select
            caught_addr <= dut.c0.g0.grid_addr[3:0]; // capture address
            caught_data <= dut.c0.g0.grid_data;      // capture data
        end
    end

    // Drive one byte into UART RX for one clock, then idle for one clock.
    task automatic send_byte(input logic [7:0] data);
        uart_rx_data = data; uart_rx_valid = 1; // present byte + valid
        @(posedge clk);
        uart_rx_valid = 0;                      // deassert after one cycle
        @(posedge clk);
    endtask

    // Send a short packet: sync 0xAA, 16-bit addr, 16-bit data (MSB first).
    task automatic send_packet(input logic [15:0] addr, input logic [15:0] data);
        send_byte(8'hAA);          // sync marker
        send_byte(addr[15:8]);     // address high byte
        send_byte(addr[7:0]);      // address low byte
        send_byte(data[15:8]);     // data high byte
        send_byte(data[7:0]);      // data low byte
    endtask

    initial begin
        int timeout;
        #20 rst_n = 1; @(posedge clk); // release reset, align to clock

        // --- Test 1: Configure Grid for Float Mode ---
        $display("Test 1: Configuring Grid for Float Mode (0x1130)");
        send_packet(16'h1130, 16'h0001);   // enable float mode
        
        // Wait dynamically for the pipeline to process the config
        timeout = 0;
        while (dut.c0.g0.is_float_mode !== 1 && timeout < 20) begin
            @(posedge clk);
            #1;
            timeout++;
        end
        
        tests++;
        if (dut.c0.g0.is_float_mode !== 1) begin   // config must have taken effect
            $display("FAIL Test 1: is_float_mode=%b", dut.c0.g0.is_float_mode);
            errors++;
        end else $display("PASS Test 1: Grid configured for Float.");

        // --- Test 2: Send Float A0 ---
        $display("Test 2: Sending Float A0 to 0x1100");
        caught_we = 0;                    // clear the sticky write flag
        send_packet(16'h1100, 16'h3F80); // 1.0 in BF16
        
        timeout = 0;
        while (caught_we !== 1 && timeout < 20) begin  // wait for the write
            @(posedge clk);
            #1;
            timeout++;
        end
        
        tests++;
        if (caught_we !== 1 || caught_data !== 16'h3F80) begin // check data routed
            $display("FAIL Test 2: we=%b data=%04h", caught_we, caught_data);
            errors++;
        end else $display("PASS Test 2: Float A0 routed.");

        // Summary.
        if (errors == 0) $display("\nTESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("\nTESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;                          // end simulation
    end
endmodule