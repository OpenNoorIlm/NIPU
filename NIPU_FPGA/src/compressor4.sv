module compressor4 (
    input  logic               clk, rst_n, ce,
    input  logic               load,
    input  logic signed [15:0] v0, v1, v2, v3,
    output logic signed [15:0] out_val,
    output logic [1:0]         out_idx,
    output logic               out_valid,
    output logic               done
);
    logic signed [15:0] val_held [0:3];
    logic [3:0]         pending;
    logic               active;

    always_ff @(posedge clk) begin
        if (ce && load) begin
            val_held[0] <= v0; val_held[1] <= v1;
            val_held[2] <= v2; val_held[3] <= v3;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pending <= 4'd0;
            active  <= 1'b0;
        end else if (ce) begin
            if (load) begin
                pending <= {(v3 != 0), (v2 != 0), (v1 != 0), (v0 != 0)};
                active  <= 1'b1;
            end else if (active && (pending == 4'd0)) begin
                active <= 1'b0;
            end else if (active && out_valid) begin
                pending[out_idx] <= 1'b0;
            end
        end
    end

    always_comb begin
        out_valid = 1'b0;
        out_idx   = 2'd0;
        out_val   = 16'sd0;
        if      (pending[0]) begin out_valid=1; out_idx=0; out_val = val_held[0]; end
        else if (pending[1]) begin out_valid=1; out_idx=1; out_val = val_held[1]; end
        else if (pending[2]) begin out_valid=1; out_idx=2; out_val = val_held[2]; end
        else if (pending[3]) begin out_valid=1; out_idx=3; out_val = val_held[3]; end
    end

    assign done = !active;
endmodule