module uart_bismillah_test (
    input  logic clk,           // H11
    input  logic uart_rx_pin,   // T13 (unused in this test)
    output logic uart_tx_pin    // M11
);
    logic sys_rst_n;
    por_gen #(.CYCLES(16)) por (
        .clk(clk), .rst_n(sys_rst_n)
    );

    logic send_start, tx_busy;
    logic [24:0] timer;

    // Trigger a new string every 1 second (27,000,000 cycles)
    always_ff @(posedge clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            timer <= 0;
            send_start <= 0;
        end else begin
            send_start <= 0;
            timer <= timer + 1;
            if (timer == 27000000) begin
                timer <= 0;
                send_start <= 1;
            end
        end
    end

    uart_string_tx #(
        .LEN(11),
        .MESSAGE("Bismillah\r\n")
    ) tx_inst (
        .clk(clk),
        .rst_n(sys_rst_n),
        .send_start(send_start),
        .tx_pin(uart_tx_pin),
        .tx_busy(tx_busy)
    );
endmodule