module echo_top (
    input  logic clk,
    input  logic uart_rx_in,
    output logic uart_tx_out
);
    // Internal Power-On Reset (matches your working uart_top.sv)
    logic [4:0] rst_cnt = 0;
    logic       rst_n;
    
    always_ff @(posedge clk) begin
        if (rst_cnt < 5'd16) begin
            rst_cnt <= rst_cnt + 5'd1;
            rst_n   <= 1'b0;
        end else begin
            rst_n   <= 1'b1;
        end
    end

    logic [7:0] rx_data;
    logic       rx_valid;
    logic       tx_busy;

    uart_rx rx_inst (
        .clk(clk), .rst_n(rst_n), .rx_pin(uart_rx_in),
        .rx_data(rx_data), .rx_valid(rx_valid)
    );

    uart_tx tx_inst (
        .clk(clk), .rst_n(rst_n),
        .tx_start(rx_valid), .tx_data(rx_data),
        .tx_pin(uart_tx_out), .tx_busy(tx_busy)
    );
endmodule