// ============================================================================
// int_mac -- configurable-width signed integer multiply-accumulate (a*b + c)
//
// Purpose:
//   Integer datapath of the NIPU MAC/PE: multiplies two signed 16-bit
//   operands whose significant width is selected at run time (int_width) and
//   adds a 32-bit signed accumulator. Used for quantized integer inference.
//
// Key inputs:
//   int_width : number of significant low bits of a and b (1..16). The
//               surrounding mac wrapper maps an encoded field value of 0
//               to 16, so 5'd16 is the full-width case.
//   a, b      : signed 16-bit operands; only bits [int_width-1:0] are used,
//               and the value is re-sign-extended from bit int_width-1.
//   c         : signed 32-bit accumulator input (the running sum).
//   clk       : unused here (the datapath is purely combinational); kept so
//               all MAC variants expose the same port list.
// Key output:
//   result    : signed 32-bit a*b + c; wraps modulo 2^32 on overflow.
//
// Algorithm / flow:
//   1. mask = (1 << int_width) - 1 selects the significant operand bits.
//   2. The sign bit at int_width-1 is replicated above the field and merged
//      with the masked value, giving a correctly sign-extended 16-bit value.
//   3. Both operands are sign-extended to 32 bits, multiplied, added to c in
//      a 33-bit sum, and the low 32 bits are returned (INT32 wrap-around).
// ============================================================================
module int_mac (
    input  logic               clk,          // unused; interface compatibility only
    input  logic [4:0]         int_width,    // significant operand width (1..16)
    input  logic signed [15:0] a, b,         // signed operands (low int_width bits used)
    input  logic signed [31:0] c,            // 32-bit signed accumulator input
    output logic signed [31:0] result        // a*b + c, 32-bit wrap-around
);
    // mask: low int_width bits set; sign_mask_*: sign fill above the field
    logic [15:0] mask, sign_mask_a, sign_mask_b;
    // operands re-sign-extended from the selected width back to 16 bits
    logic [15:0] a_eff, b_eff;
    // sign bit of each operand, located at bit int_width-1
    logic        sbit_a, sbit_b;

    // (1 << int_width) - 1 => a mask with int_width ones in the low bits
    assign mask     = (16'd1 << int_width) - 16'd1;
    // the sign of the selected field is its top bit (int_width-1)
    assign sbit_a   = a[int_width - 1];
    assign sbit_b   = b[int_width - 1];

    // replicate the sign bit into every position above the field, keeping
    // only those upper bits (~mask) => a pure sign-extension fill
    assign sign_mask_a = ~mask & {16{sbit_a}};
    assign sign_mask_b = ~mask & {16{sbit_b}};

    // merge the kept low bits with the sign fill => sign-extended value
    assign a_eff = (a & mask) | sign_mask_a;
    assign b_eff = (b & mask) | sign_mask_b;

    // widen to 32 bits so the product of two 16-bit values cannot overflow
    logic signed [31:0] a_32, b_32;
    assign a_32 = {{16{a_eff[15]}}, a_eff};   // sign-extend 16 -> 32 bits
    assign b_32 = {{16{b_eff[15]}}, b_eff};   // sign-extend 16 -> 32 bits

    // pipeline stage: register the product so the multiply and the accumulate
    // add are on separate clock paths (shortens the critical path)
    logic signed [31:0] prod_q;
    always_ff @(posedge clk) prod_q <= a_32 * b_32;

    // 33-bit sum keeps the carry-out so the addition itself does not overflow
    logic signed [32:0] sum;
    assign sum = prod_q + c;                 // c is sign-extended to 33 bits

    assign result = sum[31:0];   // INT32 accumulator, wraps on overflow (standard)
endmodule