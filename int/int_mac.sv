module int_mac (
    input  logic               clk,
    input  logic [4:0]         int_width,
    input  logic signed [15:0] a, b,
    input  logic signed [31:0] c,
    output logic signed [31:0] result
);
    logic [15:0] mask, sign_mask_a, sign_mask_b;
    logic [15:0] a_eff, b_eff;
    logic        sbit_a, sbit_b;

    assign mask     = (16'd1 << int_width) - 16'd1;
    assign sbit_a   = a[int_width - 1];
    assign sbit_b   = b[int_width - 1];

    assign sign_mask_a = ~mask & {16{sbit_a}};
    assign sign_mask_b = ~mask & {16{sbit_b}};

    assign a_eff = (a & mask) | sign_mask_a;
    assign b_eff = (b & mask) | sign_mask_b;

    logic signed [31:0] a_32, b_32, prod;
    assign a_32 = {{16{a_eff[15]}}, a_eff};
    assign b_32 = {{16{b_eff[15]}}, b_eff};
    assign prod = a_32 * b_32;

    logic signed [32:0] sum;
    assign sum = prod + c;

    assign result = sum[31:0];   // INT32 accumulator, wraps on overflow (standard)
endmodule