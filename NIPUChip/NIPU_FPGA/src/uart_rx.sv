// ============================================================================
// uart_rx.sv - 8N1 UART receiver
// ----------------------------------------------------------------------------
// rx_pin idles high; a low level marks the start bit. A counter times every bit
// as DIVISOR = CLK_FREQ/BAUD_RATE clock cycles. After the start edge the FSM
// waits half a bit to land in the middle of the start bit, verifies it, then
// samples the 8 data bits LSB first one full bit period apart, and finally
// consumes the stop bit. rx_valid pulses for one cycle with the received byte.
// ============================================================================
module uart_rx #(
    parameter integer CLK_FREQ  = 27_000_000,   // input clock frequency (Hz)
    parameter integer BAUD_RATE = 115_200       // desired UART baud rate
)(
    input  logic       clk,       // system clock
    input  logic       rst_n,     // active-low reset
    input  logic       rx_pin,    // serial input line
    output logic [7:0] rx_data,   // last received byte
    output logic       rx_valid  // one-cycle pulse when rx_data is valid
);
    localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;   // 234
    localparam integer HALF    = DIVISOR / 2;             // 117

    // IDLE: wait for start edge; START: align to start bit; DATA: 8 bits;
    // STOP: consume stop bit and publish the byte.
    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t      state;       // current FSM state
    logic [15:0] clk_cnt;      // cycles spent in the current bit period
    logic [3:0]  bit_idx;      // 0..7 index of the data bit being sampled
    logic [7:0]  shift;        // shift register assembling the received byte

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // clear the FSM and all registers
            state    <= IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            shift    <= 0;
            rx_data  <= 0;
            rx_valid <= 0;
        end else begin
            rx_valid <= 1'b0;   // default: valid is a one-cycle pulse
            case (state)
                IDLE: begin
                    clk_cnt <= 0;   // restart the bit timer
                    bit_idx <= 0;
                    if (rx_pin == 1'b0)          // falling edge = start bit
                        state <= START;
                end
                START: begin
                    // wait HALF a bit → land on the centre of the start bit
                    if (clk_cnt == HALF - 1) begin
                        clk_cnt <= 0;
                        if (rx_pin == 1'b0) state <= DATA;   // valid start
                        else                state <= IDLE;   // glitch, abort
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;          // keep counting
                    end
                end
                DATA: begin
                    // each sample is one full bit period later → mid-bit
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt        <= 0;
                        shift[bit_idx] <= rx_pin;   // sample data bit (LSB first)
                        if (bit_idx == 4'd7) state <= STOP;         // byte complete
                        else                 bit_idx <= bit_idx + 4'd1;  // next bit
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
                STOP: begin
                    // spend only HALF a bit here: the stop bit was already
                    // sampled by the last data-bit timing. Returning to IDLE at
                    // the middle of the stop bit lets the next start edge be
                    // detected at its true beginning (back-to-back frames stay
                    // phase-aligned instead of drifting half a bit).
                    if (clk_cnt == HALF - 1) begin
                        clk_cnt  <= 0;
                        rx_data  <= shift;     // publish assembled byte
                        rx_valid <= 1'b1;      // pulse for one cycle
                        state    <= IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end
endmodule