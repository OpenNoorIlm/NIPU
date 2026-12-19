// ============================================================================
// sbm_dram_model - behavioural DRAM model for the chip SBM.
//
// Purpose:
//   Holds a row-buffered memory array so the scheduler's commands can be
//   exercised end to end: an activate opens a row in a bank, a read or write
//   then transfers one word from/to that open row. Accessing a bank with no
//   open row raises row_open_err, which is how a scheduling bug becomes visible.
//
// One command per cycle: act, rd or wr (act has priority in the same cycle is
// avoided by the caller).
// ============================================================================
module sbm_dram_model #(
    parameter int NBANKS   = 4,
    parameter int ROW_BITS = 8,
    parameter int COL_BITS = 6,
    parameter int WORD     = 16,
    parameter int BANK_BITS = $clog2(NBANKS)
)(
    input  logic clk, rst_n,
    input  logic              act,
    input  logic [BANK_BITS-1:0] act_bank,
    input  logic [ROW_BITS-1:0]  act_row,
    input  logic              rd, wr,
    input  logic [BANK_BITS-1:0] bank,
    input  logic [COL_BITS-1:0]  col,
    input  logic [WORD-1:0]      wdata,
    output logic [WORD-1:0]      rdata,
    output logic                rdata_valid,
    output logic                row_open_err
);
    localparam int NROWS = 1 << ROW_BITS;
    localparam int NCOLS = 1 << COL_BITS;

    logic [WORD-1:0]    mem [0:NROWS-1][0:NCOLS-1];
    logic [ROW_BITS-1:0] open_row [0:NBANKS-1];
    logic               open_valid [0:NBANKS-1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < NBANKS; i++) begin open_valid[i] <= 0; open_row[i] <= '0; end
            rdata_valid <= 0; row_open_err <= 0; rdata <= '0;
        end else begin
            rdata_valid <= 1'b0;
            if (act) begin
                open_valid[act_bank] <= 1'b1;
                open_row[act_bank]   <= act_row;
            end
            if (rd) begin
                if (open_valid[bank]) begin
                    rdata       <= mem[open_row[bank]][col];
                    rdata_valid <= 1'b1;
                end else row_open_err <= 1'b1;
            end
            if (wr) begin
                if (open_valid[bank]) mem[open_row[bank]][col] <= wdata;
                else row_open_err <= 1'b1;
            end
        end
    end
endmodule
