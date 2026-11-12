module echo_top (
    input  logic clk,
    input  logic uart_rx_pin,
    output logic uart_tx_pin
);
    logic sys_rst_n;
    por_gen #(.CYCLES(16)) por (.clk(clk), .rst_n(sys_rst_n));

    logic [7:0] rx_data;
    logic       rx_valid;
    logic       tx_start, tx_busy;

    uart_rx uart_rx_inst (
        .clk(clk), .rst_n(sys_rst_n), .rx_pin(uart_rx_pin),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // Directly wire the RX to the TX!
    uart_tx uart_tx_inst (
        .clk(clk), .rst_n(sys_rst_n),
        .tx_start(rx_valid), .tx_data(rx_data),
        .tx_pin(uart_tx_pin), .tx_busy(tx_busy)
    );
endmodule
