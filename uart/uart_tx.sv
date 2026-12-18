// ============================================================================
// uart_tx.sv - 8N1 UART transmitter
// ----------------------------------------------------------------------------
// On tx_start the module latches tx_data and shifts out one frame: a low start
// bit, 8 data bits LSB first, and a high stop bit. Every bit is held for
// DIVISOR = CLK_FREQ/BAUD_RATE clock cycles (234 at 27 MHz / 115200 baud).
// tx_busy stays high for the whole frame; the line idles high.
// ============================================================================
module uart_tx #(
    parameter integer CLK_FREQ  = 27_000_000,   // input clock frequency (Hz)
    parameter integer BAUD_RATE = 115_200       // desired UART baud rate
)(
    input  logic       clk,       // system clock
    input  logic       rst_n,     // active-low reset
    input  logic       tx_start,  // pulse to begin sending tx_data
    input  logic [7:0] tx_data,   // byte to transmit
    output logic       tx_pin,    // serial output line
    output logic       tx_busy    // high while a frame is being sent
);
    localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;   // 234

    typedef enum logic [1:0] {
        IDLE,    // line high, waiting for tx_start
        START,   // driving start bit (0)
        DATA,    // driving 8 data bits, LSB first
        STOP     // driving stop bit (1)
    } state_t;

    state_t      state;
    logic [15:0] clk_cnt;     // cycles spent in the current state (0 .. DIVISOR-1)
    logic [2:0]  bit_idx;     // 0 .. 7 — index of the data bit being driven
    logic [7:0]  data_reg;    // latched copy of tx_data for the frame

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // initialise the FSM and frame registers
            state    <= IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            data_reg <= 0;
            tx_pin   <= 1'b1;   // idle line is high
            tx_busy  <= 1'b0;
        end else begin
            case (state)
                // ─────────────────────────────────────────────
                // IDLE: line held high. Accept tx_start, drive
                // the start bit on the same cycle so the frame
                // begins immediately.
                // ─────────────────────────────────────────────
                IDLE: begin
                    tx_pin  <= 1'b1;    // keep the line high while idle
                    tx_busy <= 1'b0;
                    clk_cnt <= 0;       // clear the bit timer
                    bit_idx <= 0;

                    if (tx_start) begin
                        data_reg <= tx_data;   // latch the byte for this frame
                        tx_pin   <= 1'b0;    // start bit begins NOW
                        tx_busy  <= 1'b1;     // frame in progress
                        state    <= START;
                    end
                end

                // ─────────────────────────────────────────────
                // START: hold tx_pin = 0 for exactly DIVISOR
                // cycles, then hand off bit 0 of the data.
                // ─────────────────────────────────────────────
                START: begin
                    if (clk_cnt == DIVISOR - 1) begin   // one full bit elapsed
                        clk_cnt <= 0;
                        bit_idx <= 0;
                        tx_pin  <= data_reg[0];   // drive bit 0
                        state   <= DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;   // hold the start bit
                    end
                end

                // ─────────────────────────────────────────────
                // DATA: 8 bits, LSB first. After bit 7, move to
                // STOP and drive the stop bit high in the same
                // clock edge.
                // ─────────────────────────────────────────────
                DATA: begin
                    if (clk_cnt == DIVISOR - 1) begin   // bit period finished
                        clk_cnt <= 0;
                        if (bit_idx == 3'd7) begin
                            tx_pin <= 1'b1;       // stop bit
                            state  <= STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;             // next bit
                            tx_pin  <= data_reg[bit_idx + 3'd1];   // LSB first
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;   // hold this data bit
                    end
                end

                // ─────────────────────────────────────────────
                // STOP: hold tx_pin = 1 for exactly DIVISOR
                // cycles, then return to IDLE.
                // ─────────────────────────────────────────────
                STOP: begin
                    if (clk_cnt == DIVISOR - 1) begin   // stop bit completed
                        clk_cnt <= 0;
                        tx_pin  <= 1'b1;      // line back to idle high
                        tx_busy <= 1'b0;      // frame finished
                        state   <= IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;   // hold the stop bit
                    end
                end
            endcase
        end
    end
endmodule