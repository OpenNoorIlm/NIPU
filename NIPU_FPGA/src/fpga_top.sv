module fpga_top (
    input  logic clk,           // H11
    input  logic uart_rx_in,    // T13
    output logic uart_tx_out    // M11
);
    logic sys_rst_n;
    por_gen #(.CYCLES(16)) por (.clk(clk), .rst_n(sys_rst_n));

    logic [7:0] rx_data;
    logic       rx_valid;
    logic       tx_start, tx_busy;
    logic [7:0] tx_data;

    uart_rx uart_rx_inst (
        .clk(clk), .rst_n(sys_rst_n), .rx_pin(uart_rx_in),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    // NIPU hierarchy: collector -> grids -> chains -> networks -> MACs
    collector nipu (
        .clk(clk), .rst_n(sys_rst_n),
        .uart_rx_data(rx_data), .uart_rx_valid(rx_valid),
        .uart_tx_start(tx_start), .uart_tx_data(tx_data),
        .uart_tx_busy(tx_busy)
    );

    uart_tx uart_tx_inst (
        .clk(clk), .rst_n(sys_rst_n),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx_pin(uart_tx_out), .tx_busy(tx_busy)
    );
endmodule