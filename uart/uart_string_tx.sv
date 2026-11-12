module uart_string_tx #(
    parameter integer CLK_FREQ  = 27_000_000,
    parameter integer BAUD_RATE = 115_200,
    
    // ─────────────────────────────────────────────
    // EDIT YOUR STRING HERE:
    // Just count the characters and set LEN to match.
    // Use \r\n for a new line (Carriage Return + Line Feed).
    // ─────────────────────────────────────────────
    parameter integer LEN       = 23, 
    parameter [8*LEN-1:0] MESSAGE = "Hello Chubby\r\nDeepSeek!"
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       send_start,  // Pulse high to start sending
    output logic       tx_pin,
    output logic       tx_busy      // High while sending the string
);
    // Internal signals for uart_tx
    logic       tx_start;
    logic [7:0] tx_data;
    logic       tx_core_busy;

    typedef enum logic [1:0] {
        IDLE,
        SEND_BYTE,
        WAIT_FOR_BUSY,
        WAIT_FOR_DONE
    } state_t;

    state_t state;
    logic [7:0] addr;

    // ─────────────────────────────────────────────
    // Controller State Machine
    // ─────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            addr        <= 0;
            tx_start    <= 0;
            tx_data     <= 0;
            tx_busy     <= 0;
        end else begin
            case (state)
                IDLE: begin
                    tx_start <= 0;
                    tx_busy  <= 0;
                    addr     <= 0;
                    if (send_start) begin
                        tx_busy <= 1'b1;
                        state   <= SEND_BYTE;
                    end
                end

                SEND_BYTE: begin
                    // Extract the byte from the string literal.
                    // addr=0 gets the first character, addr=LEN-1 gets the last.
                    tx_data  <= MESSAGE[8*(LEN-1-addr) +: 8];
                    tx_start <= 1'b1;
                    state    <= WAIT_FOR_BUSY;
                end

                WAIT_FOR_BUSY: begin
                    tx_start <= 0;
                    if (tx_core_busy) begin
                        state <= WAIT_FOR_DONE;
                    end
                end

                WAIT_FOR_DONE: begin
                    if (!tx_core_busy) begin
                        if (addr == LEN - 1) begin
                            state <= IDLE; // Finished the whole string
                        end else begin
                            addr  <= addr + 8'd1;
                            state <= SEND_BYTE; // Move to next character
                        end
                    end
                end
            endcase
        end
    end

    // ─────────────────────────────────────────────
    // Instantiate the original uart_tx module
    // ─────────────────────────────────────────────
    uart_tx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) tx_core (
        .clk      (clk),
        .rst_n    (rst_n),
        .tx_start (tx_start),
        .tx_data  (tx_data),
        .tx_pin   (tx_pin),
        .tx_busy  (tx_core_busy)
    );

endmodule