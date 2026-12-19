// ============================================================================
// sbm_interleave - address mapping for the chip SBM.
//
// Purpose:
//   Splits a byte address into the fields a scalable DRAM subsystem needs:
//   channel, bank, row and column, with the burst offset in the low bits.
//   The channel is interleaved at burst granularity (lowest field above the
//   burst offset) so consecutive bursts spread across channels - that is what
//   turns many channels into usable bandwidth.
//
// Layout (low to high):
//   [BURST_LOG-1:0]     burst offset (words inside one access)
//   [CHANNEL_LOG-1:0]   channel
//   [BANK_LOG-1:0]      bank
//   [COL_BITS-1:0]      column
//   remainder           row
//
// All parameters are power-of-two sizes.
// ============================================================================
module sbm_interleave #(
    parameter int WORD_BITS   = 2,   // bytes per word (2 = 16-bit operand)
    parameter int BURST_LOG   = 5,   // words per burst (32)
    parameter int COL_BITS    = 10,
    parameter int BANK_LOG    = 2,   // 4 banks
    parameter int CHANNEL_LOG = 3    // 8 channels
)(
    input  logic [63:0] addr,
    output logic [CHANNEL_LOG-1:0] channel,
    output logic [BANK_LOG-1:0]    bank,
    output logic [63:0]            row,
    output logic [COL_BITS-1:0]    col,
    output logic [BURST_LOG-1:0]   burst
);
    localparam int BURST_BITS = BURST_LOG + WORD_BITS;

    assign burst   = addr[BURST_BITS-1:WORD_BITS];
    assign channel = addr[BURST_BITS + CHANNEL_LOG - 1 : BURST_BITS];
    assign bank    = addr[BURST_BITS + CHANNEL_LOG + BANK_LOG - 1 : BURST_BITS + CHANNEL_LOG];
    assign col     = addr[BURST_BITS + CHANNEL_LOG + BANK_LOG + COL_BITS - 1 :
                           BURST_BITS + CHANNEL_LOG + BANK_LOG];
    assign row     = addr[63 : BURST_BITS + CHANNEL_LOG + BANK_LOG + COL_BITS];
endmodule
