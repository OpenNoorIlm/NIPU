module uart_tx #(
    parameter integer CLK_FREQ  = 27_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       tx_start,
    input  logic [7:0] tx_data,
    output logic       tx_pin,
    output logic       tx_busy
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
            state    <= IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            data_reg <= 0;
            tx_pin   <= 1'b1;
            tx_busy  <= 1'b0;
        end else begin
            case (state)
                // ─────────────────────────────────────────────
                // IDLE: line held high. Accept tx_start, drive
                // the start bit on the same cycle so the frame
                // begins immediately.
                // ─────────────────────────────────────────────
                IDLE: begin
                    tx_pin  <= 1'b1;
                    tx_busy <= 1'b0;
                    clk_cnt <= 0;
                    bit_idx <= 0;

                    if (tx_start) begin
                        data_reg <= tx_data;
                        tx_pin   <= 1'b0;    // start bit begins NOW
                        tx_busy  <= 1'b1;
                        state    <= START;
                    end
                end

                // ─────────────────────────────────────────────
                // START: hold tx_pin = 0 for exactly DIVISOR
                // cycles, then hand off bit 0 of the data.
                // ─────────────────────────────────────────────
                START: begin
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt <= 0;
                        bit_idx <= 0;
                        tx_pin  <= data_reg[0];   // drive bit 0
                        state   <= DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                // ─────────────────────────────────────────────
                // DATA: 8 bits, LSB first. After bit 7, move to
                // STOP and drive the stop bit high in the same
                // clock edge.
                // ─────────────────────────────────────────────
                DATA: begin
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt <= 0;
                        if (bit_idx == 3'd7) begin
                            tx_pin <= 1'b1;       // stop bit
                            state  <= STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                            tx_pin  <= data_reg[bit_idx + 3'd1];
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                // ─────────────────────────────────────────────
                // STOP: hold tx_pin = 1 for exactly DIVISOR
                // cycles, then return to IDLE.
                // ─────────────────────────────────────────────
                STOP: begin
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt <= 0;
                        tx_pin  <= 1'b1;
                        tx_busy <= 1'b0;
                        state   <= IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end
endmodule