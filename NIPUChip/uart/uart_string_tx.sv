// ============================================================================
// uart_string_tx.sv - send a fixed string over UART
// ----------------------------------------------------------------------------
// Walks the MESSAGE parameter character by character and feeds each byte to a
// uart_tx instance. MESSAGE is a packed vector whose leftmost character is the
// most significant byte, so addr=0 selects the first character. A send_start
// pulse begins the transfer and tx_busy stays high until the last character has
// been transmitted. LEN must equal the number of characters in MESSAGE.
// ============================================================================
module uart_string_tx #(
    parameter integer CLK_FREQ  = 27_000_000,
    parameter integer BAUD_RATE = 115_200,
    
    // ─────────────────────────────────────────────
    // EDIT YOUR STRING HERE:
    // Just count the characters and set LEN to match.
    // Use \r\n for a new line (Carriage Return + Line Feed).
    // ─────────────────────────────────────────────
    parameter integer LEN       = 23, 
    parameter [8*LEN-1:0] MESSAGE = "Hello Chubby\r\nDeepSeek!"   // string to send
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       send_start,  // Pulse high to start sending
    output logic       tx_pin,
    output logic       tx_busy      // High while sending the string
);
    // Internal signals for uart_tx
    logic       tx_start;      // one-cycle request to send tx_data
    logic [7:0] tx_data;       // character currently being sent
    logic       tx_core_busy;  // uart_tx reports a frame in progress

    typedef enum logic [1:0] {
        IDLE,           // waiting for send_start
        SEND_BYTE,      // present one character and assert tx_start
        WAIT_FOR_BUSY,  // wait until uart_tx accepts the byte
        WAIT_FOR_DONE   // wait until uart_tx finishes the frame
    } state_t;

    state_t state;          // controller FSM state
    logic [7:0] addr;       // index of the character being sent (0 .. LEN-1)

    // ─────────────────────────────────────────────
    // Controller State Machine
    // ─────────────────────────────────────────────
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // clear the FSM, the character index and the uart handshake
            state       <= IDLE;
            addr        <= 0;
            tx_start    <= 0;
            tx_data     <= 0;
            tx_busy     <= 0;
        end else begin
            case (state)
                IDLE: begin
                    tx_start <= 0;   // no byte pending
                    tx_busy  <= 0;   // not sending
                    addr     <= 0;   // start from the first character
                    if (send_start) begin
                        tx_busy <= 1'b1;    // keep busy high for the whole string
                        state   <= SEND_BYTE;
                    end
                end

                SEND_BYTE: begin
                    // Extract the byte from the string literal.
                    // addr=0 gets the first character, addr=LEN-1 gets the last.
                    tx_data  <= MESSAGE[8*(LEN-1-addr) +: 8];   // MSB char first
                    tx_start <= 1'b1;                          // request the byte
                    state    <= WAIT_FOR_BUSY;
                end

                WAIT_FOR_BUSY: begin
                    tx_start <= 0;              // tx_start is a one-cycle pulse
                    if (tx_core_busy) begin     // uart_tx accepted the byte
                        state <= WAIT_FOR_DONE;
                    end
                end

                WAIT_FOR_DONE: begin
                    if (!tx_core_busy) begin    // frame fully shifted out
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
        .CLK_FREQ  (CLK_FREQ),    // same clock as this module
        .BAUD_RATE (BAUD_RATE)   // same baud rate
    ) tx_core (
        .clk      (clk),           // system clock
        .rst_n    (rst_n),         // active-low reset
        .tx_start (tx_start),      // send request from the FSM
        .tx_data  (tx_data),       // character to send
        .tx_pin   (tx_pin),        // serial output
        .tx_busy  (tx_core_busy)   // frame-in-progress feedback
    );

endmodule