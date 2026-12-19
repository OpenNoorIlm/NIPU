// ============================================================================
// sbm_refresh - refresh scheduling for the chip SBM.
//
// Purpose:
//   DRAM cells leak and must be refreshed. This block raises refresh_req every
//   TREFI cycles and blocks servicing (can_serve low) for TRFC cycles while the
//   refresh runs, so the command scheduler knows when it must hold requests.
//   TREFI and TRFC are parameters so the policy scales with the DRAM speed
//   grade, exactly like the rest of the SBM design.
// ============================================================================
module sbm_refresh #(
    parameter int TREFI = 780,   // average interval between refreshes (cycles)
    parameter int TRFC  = 90    // refresh busy window (cycles)
)(
    input  logic clk, rst_n,
    output logic refresh_req,   // refresh should start this cycle
    output logic can_serve      // requests may be served
);
    logic [15:0] cnt;           // cycles since the last refresh
    logic [15:0] rfc_cnt;       // cycles spent inside the refresh window
    logic        in_rfc;        // refresh in progress

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= 0; rfc_cnt <= 0; in_rfc <= 0;
        end else if (in_rfc) begin
            if (rfc_cnt == TRFC[15:0] - 16'd1) begin
                in_rfc  <= 0;
                rfc_cnt <= 0;
                cnt     <= 0;
            end else rfc_cnt <= rfc_cnt + 16'd1;
        end else if (cnt == TREFI[15:0] - 16'd1) begin
            in_rfc  <= 1;
            rfc_cnt <= 0;
        end else cnt <= cnt + 16'd1;
    end

    assign refresh_req = !in_rfc && (cnt == TREFI[15:0] - 16'd1);
    assign can_serve   = !in_rfc && !refresh_req;
endmodule
