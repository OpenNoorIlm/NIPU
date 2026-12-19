// ============================================================================
// compressor4.sv -- 4:1 sparse compressor for one row of A
//
// Purpose
//   Turns four dense A values into a stream of only the non-zero ones. On
//   `load` the values are captured and a `pending` bit is set for every
//   non-zero input. While active, the lowest-index pending element is
//   presented on out_val/out_idx with out_valid for exactly one MAC beat, then
//   retired. When nothing is pending the block goes idle and `done` rises.
//
// Key inputs
//   ce      MAC clock enable (one beat every 16 cycles)
//   load    capture v0..v3 and start the stream
//   v0..v3  the four A values of this row
// Key outputs
//   out_val/out_idx/out_valid  current non-zero value, its index and its strobe
//   done    no stream in progress (the startup value is also "done")
//
// Flow
//   load        -> pending = non-zero mask, active = 1
//   each beat   -> emit lowest pending index, clear that bit
//   pending == 0 -> active = 0 -> done
// ============================================================================
module compressor4 (
    input  logic               clk, rst_n, ce,   // clock, async reset, MAC enable
    input  logic               load,             // capture inputs and start streaming
    input  logic signed [15:0] v0, v1, v2, v3,   // four dense A values of the row
    output logic signed [15:0] out_val,           // current non-zero value
    output logic [1:0]         out_idx,           // its index inside the row
    output logic               out_valid,         // out_val/out_idx are valid
    output logic               done               // stream finished / idle
);
    logic signed [15:0] val_held [0:3];   // captured copies of v0..v3
    logic [3:0]         pending;          // one bit per element still to emit
    logic               active;          // a stream is in progress

    // Value capture: the four inputs are held while the stream drains. No reset
    // is needed because pending is zero until the first load.
    always_ff @(posedge clk) begin
        if (ce && load) begin                        // capture on the load beat
            val_held[0] <= v0; val_held[1] <= v1;     // element 0 and 1
            val_held[2] <= v2; val_held[3] <= v3;     // element 2 and 3
        end
    end

    // Pending/active tracking: builds the non-zero mask on load and retires one
    // element per beat until the mask is empty.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pending <= 4'd0;      // nothing to emit
            active  <= 1'b0;      // idle, so done is high
        end else if (ce) begin    // update only on MAC beats
            if (load) begin
                pending <= {(v3 != 0), (v2 != 0), (v1 != 0), (v0 != 0)};  // non-zero mask, bit i = vi
                active  <= 1'b1;  // start draining
            end else if (active && (pending == 4'd0)) begin
                active <= 1'b0;   // everything emitted: return to idle (done next beat)
            end else if (active && out_valid) begin
                pending[out_idx] <= 1'b0;   // retire the element just presented
            end
        end
    end

    // Priority encoder: present the lowest-index pending element. Because the
    // matching pending bit is cleared on the same beat, each element is valid
    // for exactly one MAC beat.
    always_comb begin
        out_valid = 1'b0;    // default: nothing to emit
        out_idx   = 2'd0;    // default index
        out_val   = 16'sd0;  // default value
        if      (pending[0]) begin out_valid=1; out_idx=0; out_val = val_held[0]; end  // index 0 wins
        else if (pending[1]) begin out_valid=1; out_idx=1; out_val = val_held[1]; end  // index 1 next
        else if (pending[2]) begin out_valid=1; out_idx=2; out_val = val_held[2]; end  // index 2 next
        else if (pending[3]) begin out_valid=1; out_idx=3; out_val = val_held[3]; end  // index 3 last
    end

    assign done = !active;   // high while idle or fully drained
endmodule