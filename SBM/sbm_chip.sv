// ============================================================================
// sbm_chip - chip SBM top (prototype scope).
//
// Wires the pieces that are verified so far:
//   - address interleaving  (burst -> channel, bank, col, row)
//   - refresh scheduling    (periodic blocking window)
//   - command scheduling    (row-buffer activate/hit, refresh hold)
//
// The request stream is one at a time; the scheduler serves each accepted
// request exactly once. Counters expose issued commands and refreshes.
// ============================================================================
module sbm_chip #(
    parameter int BURST_LOG   = 5,
    parameter int COL_BITS    = 10,
    parameter int BANK_LOG    = 2,
    parameter int CHANNEL_LOG = 3,
    parameter int ROW_BITS    = 16,
    parameter int TREFI       = 780,
    parameter int TRFC        = 90
)(
    input  logic clk, rst_n,
    input  logic        req_valid,
    input  logic [63:0] req_addr,
    input  logic        req_write,
    input  logic [15:0] req_wdata,
    output logic        issue_activate,
    output logic        issue_valid,
    output logic        issue_write,
    output logic        ready,
    output logic [15:0] stat_issues,
    output logic [15:0] stat_activates,
    output logic [15:0] stat_refreshes,
    output logic [15:0] stat_hits,
    output logic [15:0] stat_misses,
    output logic [15:0] rdata,
    output logic        rdata_valid,
    output logic        row_open_err
);
    localparam int BANK_BITS = BANK_LOG;

    // ---- address mapping ----
    logic [CHANNEL_LOG-1:0] channel;
    logic [BANK_BITS-1:0]   bank;
    logic [ROW_BITS-1:0]    row16;
    logic [COL_BITS-1:0]    col;
    logic [BURST_LOG-1:0]   burst;
    logic [63:0] row;
    sbm_interleave #(.WORD_BITS(2), .BURST_LOG(BURST_LOG), .COL_BITS(COL_BITS),
                     .BANK_LOG(BANK_LOG), .CHANNEL_LOG(CHANNEL_LOG)) u_il (
        .addr(req_addr), .channel(channel), .bank(bank), .row(row), .col(col), .burst(burst));
    assign row16 = row[ROW_BITS-1:0];

    // ---- refresh ----
    logic refresh_req, can_serve;
    sbm_refresh #(.TREFI(TREFI), .TRFC(TRFC)) u_rf (
        .clk(clk), .rst_n(rst_n), .refresh_req(refresh_req), .can_serve(can_serve));

    // ---- command scheduling ----
    sbm_sched #(.NBANKS(1 << BANK_LOG), .ROW_BITS(ROW_BITS)) u_sc (
        .clk(clk), .rst_n(rst_n),
        .req_valid(req_valid), .req_bank(bank), .req_row(row16), .req_write(req_write),
        .can_serve(can_serve),
        .issue_activate(issue_activate), .issue_valid(issue_valid),
        .issue_write(issue_write), .ready(ready),
        .stat_hits(stat_hits), .stat_misses(stat_misses));

    // ---- DRAM model driven by the scheduled commands ----
    sbm_dram_model #(.NBANKS(1 << BANK_LOG), .ROW_BITS(ROW_BITS), .COL_BITS(COL_BITS)) u_dm (
        .clk(clk), .rst_n(rst_n),
        .act(issue_activate), .act_bank(bank), .act_row(row16),
        .rd(issue_valid && !issue_write), .wr(issue_valid && issue_write),
        .bank(bank), .col(col), .wdata(req_wdata),
        .rdata(rdata), .rdata_valid(rdata_valid), .row_open_err(row_open_err));

    // ---- counters ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin stat_issues <= 0; stat_activates <= 0; stat_refreshes <= 0; end
        else begin
            if (issue_valid)   stat_issues    <= stat_issues + 16'd1;
            if (issue_activate) stat_activates <= stat_activates + 16'd1;
            if (refresh_req)   stat_refreshes <= stat_refreshes + 16'd1;
        end
    end
endmodule
