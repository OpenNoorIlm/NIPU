import nipu_pkg::*;

module ic #(
    parameter int LEVEL = 0,          // 0=grid, 1=chain, 2=network
    parameter logic [3:0] ID = 4'd0
)(
    input  logic        clk, rst_n,
    input  logic [7:0]  rx_data,
    input  logic        rx_valid,
    output logic        tx_start,
    output logic [7:0]  tx_data,
    input  logic        tx_busy,

    input  logic        pkt_in_valid,
    input  logic [31:0] pkt_in_addr,
    input  logic [15:0] pkt_in_data,

    output logic [31:0] down_addr,
    output logic [15:0] down_data,
    output logic        down_valid,
    output logic        down_start,

    input  logic [511:0] up_c_mem,
    input  logic         up_done
);
    typedef enum logic [3:0] {
        IDLE, RX_ADDR0, RX_ADDR1, RX_ADDR2, RX_ADDR3,
        RX_DATA0, RX_DATA1,
        CHECK_ADDR, EXECUTE, TX_SETUP, TX_WAIT, TX_NEXT_BYTE
    } state_t;
    state_t state;

    logic [31:0] pkt_addr;
    logic [15:0] pkt_data;
    logic [3:0]  tx_word_idx;
    logic [3:0]  tx_nibble_idx;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            down_valid <= 0; down_start <= 0;
            tx_start <= 0;
            down_addr <= 0; down_data <= 0;
            tx_word_idx <= 0; tx_nibble_idx <= 0;
        end else begin
            down_valid <= 0;
            down_start <= 0;
            tx_start <= 0;

            case (state)
                IDLE: begin
                    if (LEVEL == 0) begin
                        if (rx_valid && rx_data == 8'hAA) state <= RX_ADDR0;
                    end else if (pkt_in_valid) begin
                        pkt_addr <= pkt_in_addr;
                        pkt_data <= pkt_in_data;
                        state <= CHECK_ADDR;
                    end
                end
                RX_ADDR0: if (rx_valid) begin pkt_addr[31:24] <= rx_data; state <= RX_ADDR1; end
                RX_ADDR1: if (rx_valid) begin pkt_addr[23:16] <= rx_data; state <= RX_ADDR2; end
                RX_ADDR2: if (rx_valid) begin pkt_addr[15:8]  <= rx_data; state <= RX_ADDR3; end
                RX_ADDR3: if (rx_valid) begin pkt_addr[7:0]   <= rx_data; state <= RX_DATA0; end
                RX_DATA0: if (rx_valid) begin pkt_data[15:8]  <= rx_data; state <= RX_DATA1; end
                RX_DATA1: if (rx_valid) begin
                    pkt_data[7:0] <= rx_data;
                    state <= CHECK_ADDR;
                end

                CHECK_ADDR: begin
                    logic match;
                    case (LEVEL)
                        0: match = (addr_grid(pkt_addr)    == ID);
                        1: match = (addr_chain(pkt_addr)   == ID);
                        default: match = (addr_network(pkt_addr) == ID);
                    endcase

                    if (match) begin
                        down_addr  <= pkt_addr;
                        down_data  <= pkt_data;
                        down_valid <= 1'b1;

                        if (addr_op(pkt_addr) == OP_START) begin
                            down_start <= 1'b1;
                            state <= EXECUTE;
                        end else begin
                            state <= IDLE;
                        end
                    end else begin
                        state <= IDLE;
                    end
                end

                EXECUTE: if (up_done) begin
                    if (LEVEL == 0) begin
                        state <= TX_SETUP;
                        tx_word_idx <= 0;
                        tx_nibble_idx <= 0;
                    end else begin
                        state <= IDLE;
                    end
                end

                TX_SETUP: begin
                    if (tx_nibble_idx < 4'd8)
                        tx_data <= hex2ascii(up_c_mem[tx_word_idx*32 + (7-tx_nibble_idx)*4 +: 4]);
                    else if (tx_nibble_idx == 4'd8)
                        tx_data <= 8'h0D;
                    else
                        tx_data <= 8'h0A;
                    tx_start <= 1'b1;
                    state <= TX_WAIT;
                end
                TX_WAIT: begin
                    tx_start <= 1'b0;
                    if (tx_busy) state <= TX_NEXT_BYTE;
                end
                TX_NEXT_BYTE: if (!tx_busy) begin
                    if (tx_nibble_idx == 4'd9) begin
                        tx_word_idx <= tx_word_idx + 1;
                        tx_nibble_idx <= 0;
                        if (tx_word_idx == 15) state <= IDLE;
                        else                   state <= TX_SETUP;
                    end else begin
                        tx_nibble_idx <= tx_nibble_idx + 1;
                        state <= TX_SETUP;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule