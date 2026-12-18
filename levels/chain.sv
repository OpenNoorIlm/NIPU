// ============================================================================
// chain.sv -- Level-2 node of the NIPU hierarchy
//             (collector -> grid -> chain -> network).
//
// Purpose
//   A chain owns one independent controller (`ic`, LEVEL=2) and one
//   compressor-sparse systolic `network`. It receives address/data packets
//   from its parent grid on the pkt_in_* bus, keeps only the packets whose
//   network address field matches ID, and turns them into load/start
//   commands for the network. When the network finishes, its 512-bit result
//   memory and done flag are bubbled back up to the grid unchanged.
//
// Key inputs
//   clk, rst_n         -- clock and active-low asynchronous reset
//   pkt_in_valid       -- a packet from the parent grid is present
//   pkt_in_addr[31:0]  -- packet address: opcode, grid/chain/network IDs,
//                         A/B bank select and word index
//   pkt_in_data[15:0]  -- payload (weight/activation word or config bits)
//
// Key outputs
//   up_done            -- the network finished the current START
//   up_mem[511:0]      -- 16 x 32-bit accumulator results (C matrix)
//
// Algorithm / flow
//   1. `ic` decodes the packet, compares the network ID with ID and, on a
//      match, drives down_addr/down_data/down_valid (+ down_start for a
//      START opcode).
//   2. A load/write opcode is forwarded to the network write port
//      (chain_we), together with the A/B bank (chain_sel) and the 4-bit
//      word index (chain_idx).
//   3. A CONFIG packet latches payload bit 0 into is_float_mode, choosing
//      the floating-point or integer MAC datapath.
//   4. A START opcode pulses chain_start; `network` runs and raises done,
//      which is forwarded to the parent as up_done together with c_mem.
// ============================================================================
import nipu_pkg::*;

module chain #(
    parameter logic [3:0] ID = 4'd0      // network ID this chain answers to
)(
    input  logic        clk, rst_n,      // clock, active-low async reset
    input  logic        pkt_in_valid,    // packet valid from the parent grid
    input  logic [31:0] pkt_in_addr,     // packet address (see header)
    input  logic [15:0] pkt_in_data,     // packet payload
    output logic        up_done,        // network finished -> parent grid
    output logic [511:0] up_mem         // network result memory -> parent grid
);
    // Command bus decoded by this chain's ic and consumed by the network.
    logic [31:0] chain_addr;             // matched packet address
    logic [15:0] chain_data;             // matched packet payload
    logic        chain_valid, chain_start; // command valid / START pulse
    logic        is_float_mode;         // latched precision select (CONFIG[0])

    // Upstream result path returned by the network.
    logic [511:0] chain_up_mem;        // 16 x 32-bit C matrix from network
    logic         chain_up_done;      // network completion flag

    // Independent controller for this level. LEVEL=2 tells it to match on the
    // network address field; ID is this chain's network number. The UART ports
    // are unused here because packets arrive from the parent grid instead.
    ic #(.LEVEL(2), .ID(ID)) chain_ic (
        .clk(clk), .rst_n(rst_n),                     // clock / reset
        .rx_data(8'd0), .rx_valid(1'b0),              // no UART receive at this level
        .tx_start(), .tx_data(), .tx_busy(1'b0),      // no UART transmit at this level
        .pkt_in_valid(pkt_in_valid), .pkt_in_addr(pkt_in_addr), .pkt_in_data(pkt_in_data), // packet from grid
        .down_addr(chain_addr), .down_data(chain_data),       // decoded command address/payload
        .down_valid(chain_valid), .down_start(chain_start),   // command strobe / START pulse
        .up_c_mem(chain_up_mem), .up_done(chain_up_done)      // network result fed back to ic
    );

    // Latch the precision selector. A CONFIG packet addressed to this network
    // carries the float/integer choice in payload bit 0; it stays latched until
    // the next CONFIG packet or a reset (default is the integer path).
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) is_float_mode <= 1'b0;                     // reset: integer mode
        else if (chain_valid && addr_op(chain_addr) == OP_CONFIG) // CONFIG addressed here
            is_float_mode <= chain_data[0];                   // bit 0 selects float
    end

    // Split the matched address into the fields the network write port needs.
    wire        chain_we  = chain_valid && (addr_op(chain_addr) == OP_LOAD); // write only on a load opcode
    wire        chain_sel = addr_ab(chain_addr);   // 0 = A memory, 1 = B memory
    wire [3:0]  chain_idx = addr_idx(chain_addr);  // word index inside A/B (16 words each)

    // The compute core: 4x4 compressor-sparse systolic network. The host_*
    // port loads A and B memories, start launches one pass, and c_mem/done
    // report the result. is_float selects the precision datapath latched above.
    network n0 (
        .clk(clk), .rst_n(rst_n), .is_float(is_float_mode),      // clock / reset / precision select
        .host_we(chain_we), .host_sel(chain_sel),                // write enable + A/B bank
        .host_addr(chain_idx), .host_wdata(chain_data),          // word index + payload
        .start(chain_start),                                    // START pulse from ic
        .c_mem(chain_up_mem), .done(chain_up_done)               // results / completion
    );

    // Expose the network's result path unchanged as this chain's upstream port.
    assign up_mem  = chain_up_mem;    // 512-bit C matrix to parent grid
    assign up_done = chain_up_done;   // completion flag to parent grid
endmodule
