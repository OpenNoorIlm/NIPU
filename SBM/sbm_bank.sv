// ============================================================================
// sbm_bank - per-bank row-buffer control for the chip SBM.
//
// Purpose:
//   Models the row buffer of each DRAM bank: a request either hits the open
//   row (cheap) or misses and requires an activate (open a new row). Counters
//   expose the hit/miss/activate rates so the scheduler and the address
//   interleaving can be judged by numbers, not by intuition.
//
// One request per cycle. A miss always opens the requested row.
// ============================================================================
module sbm_bank #(
    parameter int NBANKS   = 4,
    parameter int ROW_BITS = 16,
    parameter int BANK_BITS = $clog2(NBANKS)
)(
    input  logic                  clk, rst_n,
    input  logic                  req_valid,
    input  logic [BANK_BITS-1:0]   req_bank,
    input  logic [ROW_BITS-1:0]    req_row,
    output logic                  hit,          // requested row is open
    output logic                  activate,     // a row must be opened
    output logic [15:0]           stat_hits,
    output logic [15:0]           stat_misses,
    output logic [15:0]           stat_activates
);
    logic              open_valid [0:NBANKS-1];
    logic [ROW_BITS-1:0] open_row [0:NBANKS-1];

    always_comb begin
        hit      = req_valid && open_valid[req_bank] && (open_row[req_bank] == req_row);
        activate = req_valid && !hit;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < NBANKS; i++) begin
                open_valid[i] <= 1'b0;
                open_row[i]   <= '0;
            end
            stat_hits <= 0; stat_misses <= 0; stat_activates <= 0;
        end else if (req_valid) begin
            if (hit) stat_hits <= stat_hits + 16'd1;
            else begin
                stat_misses    <= stat_misses + 16'd1;
                stat_activates <= stat_activates + 16'd1;
                open_valid[req_bank] <= 1'b1;
                open_row[req_bank]   <= req_row;
            end
        end
    end
endmodule
