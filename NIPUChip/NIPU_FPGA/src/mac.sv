// ============================================================================
// mac.sv -- one multiply-accumulate lane of the sparse network
//
// Purpose
//   Selects one B element using the compressed A index, runs it through either
//   the integer MAC (int_mac) or the custom-float MAC (float_mac), and stores
//   the sum in a 32-bit accumulator. The accumulator is cleared by `clear`
//   (the network start pulse) and updated on every enabled beat where A is
//   valid, so one lane performs acc += a*b once per non-zero A element.
//
// Key inputs
//   ce                     MAC clock enable (one beat every 16 cycles)
//   cfg                    [0] int/float select, [4:1] int width (0 => 16),
//                          [8:5] exponent width, [12:9] mantissa width,
//                          [13] has_inf
//   a_val/a_idx/a_valid    compressed A value, its column index and its strobe
//   b0..b3                 the four B elements of this column (one per group)
// Key output
//   acc                    signed 32-bit accumulator (also fed back as addend)
//
// Flow
//   a_idx muxes b0..b3 into selected_b. Both datapaths are elaborated
//   conditionally by the USE_FLOAT/USE_INT parameters; when both exist, cfg[0]
//   picks one at runtime. The selected result is extended to 32 bits and
//   registered into acc.
// ============================================================================
module mac #(
    parameter bit USE_FLOAT = 1'b0,   // elaborate the float datapath
    parameter bit USE_INT   = 1'b1    // elaborate the integer datapath
)(
    input  logic        clk, rst_n, clear, ce,   // clock, reset, accumulator clear, MAC enable
    input  logic [15:0] cfg,                     // datapath configuration word
    input  logic signed [15:0] a_val,            // compressed A operand
    input  logic [1:0]  a_idx,                   // column index of a_val (0..3)
    input  logic        a_valid,                 // a_val is present this beat
    input  logic signed [15:0] b0, b1, b2, b3,   // B operands of this column, one per group
    output logic signed [31:0] acc               // accumulator (also the addend)
);
    logic signed [15:0] selected_b;   // B element picked by a_idx
    // Index mux: the compressed A index selects which B element is multiplied.
    always_comb begin
        case (a_idx)
            2'd0: selected_b = b0;   // A came from position 0
            2'd1: selected_b = b1;   // A came from position 1
            2'd2: selected_b = b2;   // A came from position 2
            2'd3: selected_b = b3;   // A came from position 3
        endcase
    end

    // cfg[4:1] is 4 bits, so width 16 is encoded as 0
    wire [4:0] iw_field  = {1'b0, cfg[4:1]};                       // zero-extend the 4-bit field
    wire [4:0] int_width = (iw_field == 5'd0) ? 5'd16 : iw_field;  // 0 means the full 16 bits
    wire [3:0] exp_w  = cfg[8:5];    // float exponent field width
    wire [3:0] mant_w = cfg[12:9];   // float mantissa field width
    wire has_inf      = cfg[13];     // float format uses an infinity encoding

    logic signed [31:0] int_mac_res;        // integer MAC result
    logic signed [31:0] mac_res_muxed;      // selected result fed to the accumulator
    logic signed [15:0] float_mac_res;      // float MAC result (16-bit custom float)
    logic signed [31:0] float_mac_res_ext;  // float result sign-extended to 32 bits
    assign float_mac_res_ext = {{16{float_mac_res[15]}}, float_mac_res};   // replicate the sign bit

    // Conditional datapath elaboration: only the enabled MACs are built.
    generate
        if (USE_INT) begin : g_int
            int_mac imac (
                .clk(clk), .int_width(int_width),    // runtime integer width
                .a(a_val), .b(selected_b), .c(acc),  // acc is the addend
                .result(int_mac_res)                // product + acc, wrapped to 32 bits
            );
        end

        if (USE_FLOAT) begin : g_fp
            float_mac fmac (
                .clk(clk), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),  // float format from cfg
                .a(a_val), .b(selected_b), .c(acc[15:0]),   // float accumulator is 16 bits
                .result(float_mac_res)                     // 16-bit float sum
            );
        end

        // Result mux: runtime select when both paths exist, otherwise the only one.
        if (USE_FLOAT && USE_INT) begin : g_mux_both
            assign mac_res_muxed = cfg[0] ? float_mac_res_ext : int_mac_res;   // cfg[0]: 1 = float
        end else if (USE_FLOAT) begin : g_mux_f
            assign mac_res_muxed = float_mac_res_ext;   // float only
        end else begin : g_mux_i
            assign mac_res_muxed = int_mac_res;         // int only
        end
    endgenerate

    // Accumulator register: asynchronous reset, start-pulse clear, and one
    // accumulate per enabled beat with a valid compressed A element. When
    // a_valid is low the accumulator holds its value.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= 0;                           // async reset
        else if (clear) acc <= 0;                       // start pulse: clear for a new run
        else if (ce && a_valid) acc <= mac_res_muxed;   // accumulate this beat
    end
endmodule
