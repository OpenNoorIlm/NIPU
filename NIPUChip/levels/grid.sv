// ============================================================================
// grid.sv -- Level-1 node of the NIPU hierarchy
//            (collector -> grid -> chain -> network).
//
// Purpose
//   A grid owns one independent controller (`ic`, LEVEL=1) and a bank of
//   `chain` instances (NCHAIN, default 1). It filters packets from the parent
//   collector by the chain address field, forwards matching command traffic
//   to all chains in parallel, and returns chain 0's result upward.
//
// Key inputs
//   clk, rst_n         -- clock and active-low asynchronous reset
//   pkt_in_valid       -- a packet from the parent collector is present
//   pkt_in_addr[31:0]  -- packet address (opcode + grid/chain/network IDs +
//                         A/B bank select + word index)
//   pkt_in_data[15:0]  -- payload (weight/activation word or config bits)
//
// Key outputs
//   up_done            -- chain 0 finished the current START
//   up_mem[511:0]      -- chain 0's 16 x 32-bit accumulator results
//
// Algorithm / flow
//   1. `ic` decodes the packet and compares its chain ID with ID.
//   2. On a match it drives grid_addr/grid_data/grid_valid, plus grid_start
//      for a START opcode.
//   3. The generate loop builds NCHAIN chains sharing that command bus; each
//      chain's own ic filters further on the network ID.
//   4. Only C[0] is muxed back up, matching the NCHAIN = 1 configuration
//      used today; NCHAIN > 1 would need arbitration on the return path.
// ============================================================================
import nipu_pkg::*;

module grid #(
    parameter logic [3:0] ID = 4'd0,     // chain ID this grid answers to
    parameter int NCHAIN = 1            // number of chains instantiated
)(
    input  logic        clk, rst_n,      // clock, active-low async reset
    input  logic        pkt_in_valid,    // packet valid from the parent collector
    input  logic [31:0] pkt_in_addr,     // packet address (see header)
    input  logic [15:0] pkt_in_data,     // packet payload
    output logic        up_done,        // chain 0 finished -> parent collector
    output logic [511:0] up_mem         // chain 0 result memory -> parent collector
);
    // Command bus decoded by this grid's ic and broadcast to every chain.
    logic [31:0] grid_addr;             // matched packet address
    logic [15:0] grid_data;             // matched packet payload
    logic        grid_valid, grid_start; // command valid / START pulse

    // Upstream result path selected from the chains.
    logic [511:0] grid_up_mem;        // 16 x 32-bit C matrix from chain 0
    logic         grid_up_done;      // chain 0 completion flag

    // Independent controller for this level. LEVEL=1 tells it to match on the
    // chain address field; ID is this grid's chain number. UART ports are
    // unused because packets come from the parent collector.
    ic #(.LEVEL(1), .ID(ID)) grid_ic (
        .clk(clk), .rst_n(rst_n),                     // clock / reset
        .rx_data(8'd0), .rx_valid(1'b0),              // no UART receive at this level
        .tx_start(), .tx_data(), .tx_busy(1'b0),      // no UART transmit at this level
        .pkt_in_valid(pkt_in_valid), .pkt_in_addr(pkt_in_addr), .pkt_in_data(pkt_in_data), // packet from collector
        .down_addr(grid_addr), .down_data(grid_data),        // decoded command address/payload
        .down_valid(grid_valid), .down_start(grid_start),    // command strobe / START pulse
        .up_c_mem(grid_up_mem), .up_done(grid_up_done)       // selected chain result fed back to ic
    );

    // Instantiate NCHAIN chains. All of them see the same command bus; each
    // chain's own controller decides whether the network field belongs to it.
    genvar ci;
    generate
        for (ci = 0; ci < NCHAIN; ci++) begin : C
            logic [511:0] c_mem;      // this chain's result memory
            logic         c_done;    // this chain's done flag
            chain #(.ID(ci[3:0])) c ( // chain ID = loop index (low 4 bits)
                .clk(clk), .rst_n(rst_n),           // clock / reset
                .pkt_in_valid(grid_valid),         // broadcast command valid
                .pkt_in_addr(grid_addr),           // broadcast address
                .pkt_in_data(grid_data),           // broadcast payload
                .up_done(c_done), .up_mem(c_mem)    // per-chain result
            );
        end
    endgenerate

    // Fixed return path: chain 0 only (valid while NCHAIN == 1).
    assign grid_up_mem  = C[0].c_mem;    // chain 0 result memory
    assign grid_up_done = C[0].c_done;   // chain 0 done flag

    // Expose the selected chain result as this grid's upstream port.
    assign up_mem  = grid_up_mem;    // 512-bit C matrix to parent collector
    assign up_done = grid_up_done;   // completion flag to parent collector
endmodule
