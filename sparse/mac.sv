module mac #(
    parameter bit USE_FLOAT = 1'b0,
    parameter bit USE_INT   = 1'b1
)(
    input  logic        clk, rst_n, clear,
    input  logic [15:0] cfg,
    input  logic signed [15:0] a_val,
    input  logic [1:0]  a_idx,
    input  logic        a_valid,
    input  logic signed [15:0] b0, b1, b2, b3,
    output logic signed [31:0] acc
);
    logic signed [15:0] selected_b;
    always_comb begin
        case (a_idx)
            2'd0: selected_b = b0;
            2'd1: selected_b = b1;
            2'd2: selected_b = b2;
            2'd3: selected_b = b3;
        endcase
    end

    logic [4:0] int_width = {1'b0, cfg[4:1]};
    wire [3:0] exp_w  = cfg[8:5];
    wire [3:0] mant_w = cfg[12:9];
    wire has_inf      = cfg[13];

    logic signed [31:0] int_mac_res;
    logic signed [31:0] mac_res_muxed;
    logic signed [15:0] float_mac_res;
    logic signed [31:0] float_mac_res_ext;
    assign float_mac_res_ext = {{16{float_mac_res[15]}}, float_mac_res};

    generate
        if (USE_INT) begin : g_int
            int_mac imac (
                .clk(clk), .int_width(int_width),
                .a(a_val), .b(selected_b), .c(acc),
                .result(int_mac_res)
            );
        end

        if (USE_FLOAT) begin : g_fp
            float_mac fmac (
                .clk(clk), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                .a(a_val), .b(selected_b), .c(acc[15:0]),
                .result(float_mac_res)
            );
        end

        if (USE_FLOAT && USE_INT) begin : g_mux_both
            assign mac_res_muxed = cfg[0] ? float_mac_res_ext : int_mac_res;
        end else if (USE_FLOAT) begin : g_mux_f
            assign mac_res_muxed = float_mac_res_ext;
        end else begin : g_mux_i
            assign mac_res_muxed = int_mac_res;
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= 0;
        else if (clear) acc <= 0;
        else if (a_valid) acc <= mac_res_muxed;
    end
endmodule
