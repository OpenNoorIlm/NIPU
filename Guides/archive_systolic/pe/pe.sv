module pe (
    input  logic        clk, rst_n,
    input  logic        is_float,
    input  logic [4:0]  int_width,
    input  logic [3:0]  exp_w, mant_w,
    input  logic        has_inf,
    input  logic        clear,
    input  logic        a_valid, b_valid,
    input  logic signed [15:0] a_in, b_in,
    output logic        a_valid_out, b_valid_out,
    output logic signed [15:0] a_out, b_out,
    output logic signed [31:0] acc,
    output logic        skipped
);
    // ---- Flow-through ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_out <= 16'd0; b_out <= 16'd0;
            a_valid_out <= 1'b0; b_valid_out <= 1'b0;
        end else begin
            a_out <= a_in; b_out <= b_in;
            a_valid_out <= a_valid; b_valid_out <= b_valid;
        end
    end

    // ---- The DeZeronator (Zero Detection) ----
    wire [15:0] int_mask = (16'd1 << int_width) - 16'd1;
    wire [15:0] float_exp_mask = (16'd1 << exp_w) - 16'd1;

    wire int_a_zero   = ((a_in & int_mask) == 16'd0);
    wire int_b_zero   = ((b_in & int_mask) == 16'd0);
    wire float_a_zero = (((a_in >> mant_w) & float_exp_mask) == 16'd0);
    wire float_b_zero = (((b_in >> mant_w) & float_exp_mask) == 16'd0);

    wire a_is_zero = is_float ? float_a_zero : int_a_zero;
    wire b_is_zero = is_float ? float_b_zero : int_b_zero;

    wire valid_now = a_valid & b_valid;
    wire skip_now  = valid_now & (a_is_zero | b_is_zero);
    assign skipped = skip_now;

    // ---- BYPASS THE MAC (The Magic) ----
    // If we detect a zero, force the MAC inputs to 0 to save power.
    wire signed [15:0] mac_a = skip_now ? 16'sd0 : a_in;
    wire signed [15:0] mac_b = skip_now ? 16'sd0 : b_in;

    // ---- MACs (Gated by DeZeronator) ----
    logic signed [31:0] int_acc, int_mac_result;
    logic signed [15:0] float_acc, float_mac_result;

    int_mac imac(
        .clk(clk), .int_width(int_width),
        .a(mac_a), .b(mac_b), .c(int_acc), // <-- Gated inputs
        .result(int_mac_result)
    );
    float_mac fmac(
        .clk(clk), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
        .a(mac_a), .b(mac_b), .c(float_acc), // <-- Gated inputs
        .result(float_mac_result)
    );

    // ---- Accumulator ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            int_acc <= 32'sd0;
            float_acc <= 16'sd0;
        end else if (clear) begin
            int_acc <= 32'sd0;
            float_acc <= 16'sd0;
        end else if (valid_now & ~skip_now) begin
            int_acc <= int_mac_result;
            float_acc <= float_mac_result;
        end
    end

    assign acc = is_float ? {16'd0, float_acc} : int_acc;
endmodule