// ============================================================================
// ic.sv - "independent controller": one node of the NIPU hierarchy
// ----------------------------------------------------------------------------
// Every level (collector, grid, chain) contains an ic. It receives a command
// packet, checks whether the packet's address selects this node (ID), and
// forwards the packet down the hierarchy. The LEVEL 0 instance is the
// UART-facing collector; LEVEL 1 sits in a grid and LEVEL 2 in a chain.
//
// Packet format (32-bit address + 16-bit data):
//   LEVEL 0 (UART): 0xAA | addr[31:24] | addr[23:16] | addr[15:8] | addr[7:0]
//                        | data[15:8] | data[7:0]      (all bytes MSB first)
//   LEVEL 1/2:      pkt_in_addr / pkt_in_data, already framed by the parent.
//   Address bits [17:16] carry the opcode (see nipu_pkg.op_t); the remaining
//   bits encode the target level/node/memory location.
//
// Outputs: down_* forwards an accepted packet to the children; tx_* drives the
// UART transmitter (LEVEL 0 only) with an ASCII-hex dump of up_c_mem after the
// datapath asserts up_done.
// ============================================================================
import nipu_pkg::*;

module ic #(
    parameter int LEVEL = 0,          // 0=grid, 1=chain, 2=network
    parameter logic [3:0] ID = 4'd0    // node id compared against the address
)(
    input  logic        clk, rst_n,    // clock, active-low reset
    // UART byte interface (used by the LEVEL 0 / collector instance)
    input  logic [7:0]  rx_data,
    input  logic        rx_valid,
    output logic        tx_start,
    output logic [7:0]  tx_data,
    input  logic        tx_busy,

    // packet interface from the parent IC
    input  logic        pkt_in_valid,
    input  logic [31:0] pkt_in_addr,
    input  logic [15:0] pkt_in_data,

    // packet interface to the children
    output logic [31:0] down_addr,
    output logic [15:0] down_data,
    output logic        down_valid,
    output logic        down_start,

    // result memory read back from the children
    input  logic [511:0] up_c_mem,
    input  logic         up_done
);
    // FSM: receive a packet byte by byte, decide whether it targets this node,
    // then either forward it or stream the result memory back over UART.
    typedef enum logic [3:0] {
        IDLE, RX_ADDR0, RX_ADDR1, RX_ADDR2, RX_ADDR3,   // wait, then address bytes
        RX_DATA0, RX_DATA1,                            // 16-bit payload bytes
        CHECK_ADDR, EXECUTE, TX_SETUP, TX_WAIT, TX_NEXT_BYTE  // dispatch, wait, UART dump
    } state_t;
    state_t state;                               // current FSM state

    logic [31:0] pkt_addr;      // assembled/latched packet address
    logic [15:0] pkt_data;      // assembled/latched packet data
    logic [3:0]  tx_word_idx;   // 0..15: which 32-bit word of up_c_mem to send
    logic [3:0]  tx_nibble_idx; // 0..7 hex nibbles, 8=CR, 9=LF

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // reset the FSM and all registered outputs
            state <= IDLE;
            down_valid <= 0; down_start <= 0;
            tx_start <= 0;
            down_addr <= 0; down_data <= 0;
            tx_word_idx <= 0; tx_nibble_idx <= 0;
        end else begin
            // these outputs are pulses: default low, raised only in the state
            // that needs them
            down_valid <= 0;
            down_start <= 0;
            tx_start <= 0;

            case (state)
                IDLE: begin
                    if (LEVEL == 0) begin
                        // root: a UART 0xAA byte starts a new packet
                        if (rx_valid && rx_data == 8'hAA) state <= RX_ADDR0;
                    end else if (pkt_in_valid) begin
                        // lower levels: latch the packet forwarded by the parent
                        pkt_addr <= pkt_in_addr;
                        pkt_data <= pkt_in_data;
                        state <= CHECK_ADDR;
                    end
                end
                // Shift in the address MSB first; each byte advances one state.
                RX_ADDR0: if (rx_valid) begin pkt_addr[31:24] <= rx_data; state <= RX_ADDR1; end
                RX_ADDR1: if (rx_valid) begin pkt_addr[23:16] <= rx_data; state <= RX_ADDR2; end
                RX_ADDR2: if (rx_valid) begin pkt_addr[15:8]  <= rx_data; state <= RX_ADDR3; end
                RX_ADDR3: if (rx_valid) begin pkt_addr[7:0]   <= rx_data; state <= RX_DATA0; end
                // Then the 16-bit payload, MSB first.
                RX_DATA0: if (rx_valid) begin pkt_data[15:8]  <= rx_data; state <= RX_DATA1; end
                RX_DATA1: if (rx_valid) begin
                    pkt_data[7:0] <= rx_data;
                    state <= CHECK_ADDR;   // packet complete
                end

                CHECK_ADDR: begin
                    logic match;   // does the address select this IC?
                    case (LEVEL)
                        // Compare the address field that encodes this level's
                        // position against ID (naming follows the LEVEL comment:
                        // 0=grid, 1=chain, 2=network).
                        0: match = (addr_grid(pkt_addr)    == ID);
                        1: match = (addr_chain(pkt_addr)   == ID);
                        default: match = (addr_network(pkt_addr) == ID);
                    endcase

                    if (match) begin
                        // Forward the packet to the children ...
                        down_addr  <= pkt_addr;
                        down_data  <= pkt_data;
                        down_valid <= 1'b1;

                        // A START command also kicks the datapath, so wait for
                        // its done flag before returning the result.
                        if (addr_op(pkt_addr) == OP_START) begin
                            down_start <= 1'b1;
                            state <= EXECUTE;
                        end else begin
                            state <= IDLE;   // write/read/config: nothing to wait for
                        end
                    end else begin
                        state <= IDLE;       // not for me: drop the packet
                    end
                end

                EXECUTE: if (up_done) begin
                    if (LEVEL == 0) begin
                        // root: dump the 512-bit result over UART
                        state <= TX_SETUP;
                        tx_word_idx <= 0;
                        tx_nibble_idx <= 0;
                    end else begin
                        state <= IDLE;   // lower levels just finish
                    end
                end

                TX_SETUP: begin
                    // Pick the next character: 8 hex digits per 32-bit word
                    // (most-significant nibble first), then CR, then LF.
                    if (tx_nibble_idx < 4'd8)
                        tx_data <= hex2ascii(up_c_mem[tx_word_idx*32 + (7-tx_nibble_idx)*4 +: 4]);
                    else if (tx_nibble_idx == 4'd8)
                        tx_data <= 8'h0D;   // carriage return
                    else
                        tx_data <= 8'h0A;   // line feed
                    tx_start <= 1'b1;        // request one UART byte
                    state <= TX_WAIT;
                end
                TX_WAIT: begin
                    tx_start <= 1'b0;        // tx_start is a one-cycle pulse
                    if (tx_busy) state <= TX_NEXT_BYTE;  // transmitter accepted it
                end
                TX_NEXT_BYTE: if (!tx_busy) begin
                    if (tx_nibble_idx == 4'd9) begin
                        // CR/LF pair done -> advance to the next 32-bit word
                        tx_word_idx <= tx_word_idx + 1;
                        tx_nibble_idx <= 0;
                        if (tx_word_idx == 15) state <= IDLE;  // all 16 words sent
                        else                   state <= TX_SETUP;
                    end else begin
                        tx_nibble_idx <= tx_nibble_idx + 1;    // next character
                        state <= TX_SETUP;
                    end
                end
                default: state <= IDLE;      // recover from an illegal state
            endcase
        end
    end
endmodule