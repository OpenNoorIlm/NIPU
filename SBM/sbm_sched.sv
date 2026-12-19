// ============================================================================
// sbm_sched - command scheduling for the chip SBM.
//
// Purpose:
//   Takes one pending request and turns it into DRAM commands: if the row is
//   already open in that bank it issues the access directly, otherwise it
//   issues an activate first and accesses on the following cycle. It holds
//   everything while the refresh scheduler says the memory is busy.
//
// Protocol (one request at a time):
//   req_valid/req_bank/req_row/req_write in
//   issue_activate/issue_valid/issue_write out (1-cycle pulses)
//   ready pulses when the request has been issued
// ============================================================================
module sbm_sched #(
    parameter int NBANKS   = 4,
    parameter int ROW_BITS = 16,
    parameter int BANK_BITS = $clog2(NBANKS)
)(
    input  logic clk, rst_n,
    input  logic                req_valid,
    input  logic [BANK_BITS-1:0] req_bank,
    input  logic [ROW_BITS-1:0]  req_row,
    input  logic                req_write,
    input  logic                can_serve,      // from the refresh scheduler
    output logic                issue_activate,
    output logic                issue_valid,
    output logic                issue_write,
    output logic                ready,
    output logic [15:0]         stat_hits,
    output logic [15:0]         stat_misses
);
    typedef enum logic [1:0] {IDLE, ACT, ISSUE} st_t;
    st_t state;

    logic               open_valid [0:NBANKS-1];
    logic [ROW_BITS-1:0] open_row [0:NBANKS-1];

    logic [BANK_BITS-1:0] b_q;
    logic [ROW_BITS-1:0]  r_q;
    logic                w_q;

    logic hit, serving;   // serving: the current request was already accepted
    assign hit = req_valid && open_valid[req_bank] && (open_row[req_bank] == req_row);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < NBANKS; i++) begin
                open_valid[i] <= 1'b0;
                open_row[i]   <= '0;
            end
            state <= IDLE; b_q <= '0; r_q <= '0; w_q <= 0; serving <= 0;
            stat_hits <= 0; stat_misses <= 0;
            issue_activate <= 0; issue_valid <= 0; issue_write <= 0; ready <= 0;
        end else begin
            issue_activate <= 0; issue_valid <= 0; issue_write <= 0; ready <= 0;
            if (!req_valid) serving <= 1'b0;      // request withdrawn: accept the next one
            case (state)
                IDLE: if (req_valid && can_serve && !serving) begin
                    serving <= 1'b1;
                    if (hit) begin
                        issue_valid <= 1; issue_write <= req_write; ready <= 1;
                        stat_hits <= stat_hits + 16'd1;
                    end else begin
                        issue_activate <= 1;
                        stat_misses <= stat_misses + 16'd1;
                        b_q <= req_bank; r_q <= req_row; w_q <= req_write;
                        state <= ACT;
                    end
                end
                ACT: if (can_serve) begin
                    open_valid[b_q] <= 1'b1;
                    open_row[b_q]   <= r_q;
                    state <= ISSUE;
                end
                ISSUE: if (can_serve) begin
                    issue_valid <= 1; issue_write <= w_q; ready <= 1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
