module mac (
    input  logic        clk, rst_n, clear,
    input  logic        is_float,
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

    logic signed [31:0] int_mac_res;
    logic signed [15:0] float_mac_res;
    logic signed [31:0] mac_res_muxed;

    int_mac imac (
        .clk(clk), .int_width(5'd8),
        .a(a_val), .b(selected_b), .c(acc),
        .result(int_mac_res)
    );

    float_mac fmac (
        .clk(clk), .exp_w(4'd8), .mant_w(4'd7), .has_inf(1'b1), // BF16 defaults
        .a(a_val), .b(selected_b), .c(acc[15:0]), // Simplified float c
        .result(float_mac_res)
    );

    assign mac_res_muxed = is_float ? {{16{float_mac_res[15]}}, float_mac_res} : int_mac_res;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= 0;
        else if (clear) acc <= 0;
        else if (a_valid) acc <= mac_res_muxed;
    end
endmodule