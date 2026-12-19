module heartbeat (
    input  logic clk,
    input  logic uart_rx_pin,
    output logic uart_tx_pin
);
    assign uart_tx_pin = uart_rx_pin;
endmodule