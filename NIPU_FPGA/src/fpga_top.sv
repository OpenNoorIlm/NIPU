// ============================================================================
// fpga_top - board top level: UART bridge to the NIPU accelerator.
//
// Purpose:
//   FPGA top level for the NIPU design. It instantiates the power-on reset,
//   the UART receiver/transmitter and the NIPU hierarchy rooted at the
//   `collector`, which decodes host packets and drives the accelerator.
//
// Key inputs/outputs:
//   clk         - board clock (pin H11).
//   uart_rx_in  - host serial input (pin T13).
//   uart_tx_out - host serial output (pin M11).
//
// Algorithm / flow:
//   1. por_gen generates sys_rst_n for CYCLES(16) clocks after power-up.
//   2. uart_rx converts the serial stream into (rx_data, rx_valid) bytes.
//   3. collector decodes the host protocol, drives the NIPU hierarchy and
//      returns response bytes through (tx_start, tx_data, tx_busy).
//   4. uart_tx serializes those bytes back to the host.
// ============================================================================
module fpga_top (
    input  logic clk,           // H11
    input  logic uart_rx_in,    // T13
    output logic uart_tx_out    // M11
);
    logic sys_rst_n;            // active-low reset from the POR
    por_gen #(.CYCLES(16)) por (.clk(clk), .rst_n(sys_rst_n)); // 16-clock power-on reset

    logic [7:0] rx_data;        // byte received from the host
    logic       rx_valid;       // 1-cycle strobe: rx_data is valid
    logic       tx_start, tx_busy; // TX request strobe / TX busy handshake
    logic [7:0] tx_data;        // byte to transmit back to the host

    uart_rx uart_rx_inst (      // UART receiver: serial -> byte
        .clk(clk), .rst_n(sys_rst_n), .rx_pin(uart_rx_in),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // NIPU hierarchy: collector -> grids -> chains -> networks -> MACs
    collector nipu (           // protocol decoder + accelerator controller
        .clk(clk), .rst_n(sys_rst_n),
        .uart_rx_data(rx_data), .uart_rx_valid(rx_valid),  // host packets in
        .uart_tx_start(tx_start), .uart_tx_data(tx_data),  // responses out
        .uart_tx_busy(tx_busy)
    );

    uart_tx uart_tx_inst (      // UART transmitter: byte -> serial
        .clk(clk), .rst_n(sys_rst_n),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx_pin(uart_tx_out), .tx_busy(tx_busy)
    );
endmodule