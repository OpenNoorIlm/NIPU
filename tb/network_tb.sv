`timescale 1ns/1ps
import nipu_pkg::*;

module network_tb;
    logic clk = 0, rst_n = 0;
    logic [7:0] uart_rx_data = 0;
    logic uart_rx_valid = 0;
    logic uart_tx_start;
    logic [7:0] uart_tx_data;
    logic uart_tx_busy = 0;

    int errors = 0, tests = 0;
    
    network dut (.*);
    always #5 clk = ~clk;

    // Sticky flags to catch 1-cycle pulses
    logic caught_we = 0, caught_sel = 0;
    logic [3:0] caught_addr = 0;
    logic [15:0] caught_data = 0;

    always @(posedge clk) begin
        if (dut.c0.g0.grid_we) begin
            caught_we <= 1;
            caught_sel <= dut.c0.g0.grid_sel;
            caught_addr <= dut.c0.g0.grid_addr[3:0];
            caught_data <= dut.c0.g0.grid_data;
        end
    end

    task automatic send_byte(input logic [7:0] data);
        uart_rx_data = data; uart_rx_valid = 1;
        @(posedge clk);
        uart_rx_valid = 0;
        @(posedge clk);
    endtask

    task automatic send_packet(input logic [15:0] addr, input logic [15:0] data);
        send_byte(8'hAA);
        send_byte(addr[15:8]);
        send_byte(addr[7:0]);
        send_byte(data[15:8]);
        send_byte(data[7:0]);
    endtask

    initial begin
        int timeout;
        #20 rst_n = 1; @(posedge clk);

        // --- Test 1: Configure Grid for Float Mode ---
        $display("Test 1: Configuring Grid for Float Mode (0x1130)");
        send_packet(16'h1130, 16'h0001);
        
        // Wait dynamically for the pipeline to process the config
        timeout = 0;
        while (dut.c0.g0.is_float_mode !== 1 && timeout < 20) begin
            @(posedge clk);
            #1;
            timeout++;
        end
        
        tests++;
        if (dut.c0.g0.is_float_mode !== 1) begin
            $display("FAIL Test 1: is_float_mode=%b", dut.c0.g0.is_float_mode);
            errors++;
        end else $display("PASS Test 1: Grid configured for Float.");

        // --- Test 2: Send Float A0 ---
        $display("Test 2: Sending Float A0 to 0x1100");
        caught_we = 0; 
        send_packet(16'h1100, 16'h3F80); // 1.0 in BF16
        
        timeout = 0;
        while (caught_we !== 1 && timeout < 20) begin
            @(posedge clk);
            #1;
            timeout++;
        end
        
        tests++;
        if (caught_we !== 1 || caught_data !== 16'h3F80) begin
            $display("FAIL Test 2: we=%b data=%04h", caught_we, caught_data);
            errors++;
        end else $display("PASS Test 2: Float A0 routed.");

        if (errors == 0) $display("\nTESTBENCH PASSED: %0d tests, 0 errors", tests);
        else             $display("\nTESTBENCH FAILED: %0d tests, %0d errors", tests, errors);
        $finish;
    end
endmodule