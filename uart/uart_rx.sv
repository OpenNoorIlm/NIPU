module uart_rx #(
    parameter integer CLK_FREQ  = 27_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       rx_pin,
    output logic [7:0] rx_data,
    output logic       rx_valid
);
    localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;   // 234
    localparam integer HALF    = DIVISOR / 2;             // 117

    typedef enum logic [1:0] {IDLE, START, DATA, STOP} state_t;
    state_t      state;
    logic [15:0] clk_cnt;
    logic [3:0]  bit_idx;
    logic [7:0]  shift;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 0;
            shift    <= 0;
            rx_data  <= 0;
            rx_valid <= 0;
        end else begin
            rx_valid <= 1'b0;
            case (state)
                IDLE: begin
                    clk_cnt <= 0;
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
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
                DATA: begin
                    // each sample is one full bit period later → mid-bit
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt        <= 0;
                        shift[bit_idx] <= rx_pin;
                        if (bit_idx == 4'd7) state <= STOP;
                        else                 bit_idx <= bit_idx + 4'd1;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
                STOP: begin
                    if (clk_cnt == DIVISOR - 1) begin
                        clk_cnt  <= 0;
                        rx_data  <= shift;
                        rx_valid <= 1'b1;
                        state    <= IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end
            endcase
        end
    end
endmodule