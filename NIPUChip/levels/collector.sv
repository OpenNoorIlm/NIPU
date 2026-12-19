// ============================================================================
// collector.sv -- Level-0 root of the NIPU hierarchy
//                  (collector -> grid -> chain -> network).
//
// Purpose
//   The collector is the UART-facing node. Its `ic` (LEVEL=0) parses the
//   serial packet stream (0xAA sync, 4 address bytes, 2 data bytes), filters
//   packets by grid ID, and drives the decoded command bus down to the grids.
//   After a START it waits for the result and hex-dumps the 512-bit memory
//   back over UART, one 32-bit word per line.
//
// Key inputs
//   clk, rst_n               -- clock and active-low asynchronous reset
//   uart_rx_data[7:0]         -- received UART byte
//   uart_rx_valid            -- received byte is valid
//   uart_tx_busy             -- transmitter busy (flow control)
//
// Key outputs
//   uart_tx_start            -- push one byte into the transmitter
//   uart_tx_data[7:0]         -- byte to send (hex nibble, CR or LF)
//
// Algorithm / flow
//   1. ic collects the UART bytes into a 32-bit address and 16-bit payload.
//   2. It compares the grid ID with ID and, on a match, drives
//      coll_addr/coll_data/coll_valid (+ coll_start for a START opcode).
//   3. The generate loop builds NGRID grids sharing that command bus; each
//      grid's own ic filters further on the chain ID.
//   4. For a START, ic waits for up_done and then streams the 16 32-bit words
//      as ASCII hex, each word followed by CR/LF.
//   5. Only G[0] is connected to the ic result path, so NGRID > 1 would need
//      arbitration on the return path (NGRID = 1 is used today).
// ============================================================================
import nipu_pkg::*;

module collector #(
    parameter logic [3:0] ID = 4'd0,     // grid ID this collector answers to
    parameter int NGRID = 1            // number of grids instantiated
)(
    input  logic        clk, rst_n,          // clock, active-low async reset
    input  logic [7:0]  uart_rx_data,        // UART receive byte
    input  logic        uart_rx_valid,       // UART receive byte valid
    output logic        uart_tx_start,       // start one UART transmit byte
    output logic [7:0]  uart_tx_data,        // UART transmit byte
    input  logic        uart_tx_busy         // UART transmitter busy
);
    // Command bus decoded by this collector's ic and broadcast to every grid.
    logic [31:0] coll_addr;             // matched packet address
    logic [15:0] coll_data;             // matched packet payload
    logic        coll_valid, coll_start; // command valid / START pulse

    // Upstream result path selected from the grids and returned to ic.
    logic [511:0] coll_up_mem;        // 16 x 32-bit C matrix from grid 0
    logic         coll_up_done;      // grid 0 completion flag

    // The root controller: it receives UART bytes, parses packets, executes
    // them, and drives the UART transmitter with the hex dump of the result.
    // LEVEL=0 selects the UART receive path and matching on the grid field.
    ic #(.LEVEL(0), .ID(ID)) coll_ic (
        .clk(clk), .rst_n(rst_n),                          // clock / reset
        .rx_data(uart_rx_data), .rx_valid(uart_rx_valid),  // UART receive byte
        .tx_start(uart_tx_start), .tx_data(uart_tx_data), .tx_busy(uart_tx_busy), // UART transmit
        .pkt_in_valid(1'b0), .pkt_in_addr(32'd0), .pkt_in_data(16'd0), // no parent: root level
        .down_addr(coll_addr), .down_data(coll_data),        // decoded command address/payload
        .down_valid(coll_valid), .down_start(coll_start),    // command strobe / START pulse
        .up_c_mem(coll_up_mem), .up_done(coll_up_done)       // grid 0 result fed back to ic
    );

    // Instantiate NGRID grids. All of them see the same command bus; each
    // grid's own controller decides whether the chain field belongs to it.
    genvar gi;
    generate
        for (gi = 0; gi < NGRID; gi++) begin : G
            logic [511:0] g_mem;      // this grid's result memory
            logic         g_done;    // this grid's done flag
            grid #(.ID(gi[3:0])) g (  // grid ID = loop index (low 4 bits)
                .clk(clk), .rst_n(rst_n),           // clock / reset
                .pkt_in_valid(coll_valid),         // broadcast command valid
                .pkt_in_addr(coll_addr),           // broadcast address
                .pkt_in_data(coll_data),           // broadcast payload
                .up_done(g_done), .up_mem(g_mem)    // per-grid result
            );
        end
    endgenerate

    // Fixed return path: grid 0 only (valid while NGRID == 1).
    assign coll_up_mem  = G[0].g_mem;    // grid 0 result memory
    assign coll_up_done = G[0].g_done;   // grid 0 done flag
endmodule
