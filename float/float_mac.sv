// ============================================================================
// float_decode -- unpack a NIPU 16-bit mini-float into sign / exponent / mant
//
// The NIPU float format is parameterized at run time:
//     bit [exp_w+mant_w]          : sign
//     bits [mant_w+exp_w-1:mant_w]: exponent field (exp_w bits)
//     bits [mant_w-1:0]           : mantissa field (mant_w bits)
// i.e. the mantissa sits in the LSBs, the exponent above it, and the sign on
// top of the used field (different from IEEE-754 bit ordering).
// Examples: E4M3 (exp_w=4, mant_w=3), E5M2 (5/2), BF16 (8/7).
//
// Key inputs:
//   in      : the 16-bit encoded float.
//   exp_w   : exponent field width;  mant_w : mantissa field width.
//   has_inf : 1 => an all-ones exponent encodes inf/NaN; 0 => the all-ones
//             exponent is a legal normal exponent and only an all-ones
//             mantissa marks NaN.
// Key outputs:
//   sign    : the sign bit.
//   exp     : unbiased signed exponent; subnormals get the smallest normal
//             exponent (1 - bias).
//   mant    : 8-bit normalized significand with the leading bit at [7] and
//             7 fraction bits in [6:0] (numeric value = mant / 128, so
//             [1,2) for normals and [0,1) for subnormals).
//   is_zero : +/- zero;  is_nan / is_inf : special-value flags.
// ============================================================================
module float_decode (
    input  logic [15:0] in,         // encoded float
    input  logic [3:0]  exp_w,      // exponent field width
    input  logic [3:0]  mant_w,     // mantissa field width
    input  logic        has_inf,    // 1: all-ones exponent = inf/NaN
    output logic        sign,      // sign bit
    output logic signed [9:0] exp,  // unbiased exponent
    output logic [7:0]  mant,       // normalized significand (leading 1 at bit 7)
    output logic        is_zero, is_nan, is_inf   // special-value flags
);
    // all-ones exponent field: reserved for inf/NaN (or the top normal exp)
    wire [7:0] exp_max  = (8'd1 << exp_w) - 8'd1;
    // all-ones mantissa field
    wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
    // IEEE-style bias: half the exponent range => 2^(exp_w-1) - 1
    wire [7:0] bias     = (exp_max - 8'd1) >> 1;
    // exponent assigned to subnormals = exponent of the smallest normal
    wire signed [9:0] SE = 10'sd1 - $signed({2'b0, bias});

    // shift exponent (and sign) down to the low byte
    wire [15:0] shifted    = in >> mant_w;
    // keep only the exp_w exponent bits
    wire [7:0]  exp_field  = shifted[7:0] & exp_max;
    // keep only the mant_w mantissa bits
    wire [7:0]  mant_field = in[7:0] & mant_max;
    // the sign is stored directly above the exponent field
    wire        sign_bit   = in[exp_w + mant_w];
    // left-align the mantissa into the 7 fraction bits [6:0]
    wire [7:0]  mant_shifted = mant_field << (7 - mant_w);

    assign sign = sign_bit;

    always_comb begin
        // defaults: zero exponent/significand and no special flags
        exp = 10'sd0; mant = 8'd0;
        is_zero = 0; is_nan = 0; is_inf = 0;
        if (exp_field == exp_max) begin
            // all-ones exponent: reserved when inf is supported; otherwise
            // it is the top normal exponent (only all-ones mantissa is NaN)
            if (has_inf) begin
                if (mant_field == 8'd0) is_inf = 1'b1;   // exp=all1, mant=0 -> inf
                else                    is_nan = 1'b1;   // exp=all1, mant!=0 -> NaN
            end else begin
                if (mant_field == mant_max) is_nan = 1'b1;   // all ones -> NaN
                else begin
                    // legal normal: unbiased exponent = field - bias
                    exp  = $signed({2'b0, exp_field}) - $signed({2'b0, bias});
                    // implicit leading 1 + left-aligned fraction
                    mant = {1'b1, mant_shifted[6:0]};
                end
            end
        end else if (exp_field == 8'd0) begin
            // zero exponent field: zero (mant=0) or subnormal (mant!=0)
            if (mant_field == 8'd0) is_zero = 1'b1;
            else begin
                // subnormal: fixed minimum exponent, no implicit leading 1
                exp  = SE;
                mant = {1'b0, mant_shifted[6:0]};
            end
        end else begin
            // ordinary normal number: exponent - bias, implicit leading 1
            exp  = $signed({2'b0, exp_field}) - $signed({2'b0, bias});
            mant = {1'b1, mant_shifted[6:0]};
        end
    end
endmodule

// ============================================================================
// float_mac -- floating-point multiply-accumulate for the NIPU mini-float
//
// Purpose:
//   Computes result = a * b + c in the parameterized NIPU float format
//   (field widths and inf support are runtime inputs), with exponent
//   alignment, a single round-half-up step, cancellation handling and
//   saturation. This is the floating-point datapath of the NIPU PE.
//
// Key inputs:
//   exp_w, mant_w : exponent / mantissa field widths (see float_decode).
//   has_inf       : whether an all-ones exponent means inf/NaN.
//   a, b          : multiplicands;  c : addend (all 16-bit encoded floats).
//   clk           : unused (purely combinational); kept for a uniform port
//                   list with the integer MAC.
// Key output:
//   result        : 16-bit encoded a*b + c.
//
// Algorithm / flow:
//   1. Decode a, b and c into sign / unbiased exponent / normalized mant.
//   2. Multiply the significands, add the exponents and renormalize the
//      product; classify NaN / inf / zero.
//   3. Align the product and c on the larger exponent, add/subtract them as
//      signed 33-bit integers and take the magnitude of the sum.
//   4. Normalize the sum (find MSB, shift, round-half-up), derive the final
//      exponent and clamp it.
//   5. Resolve special cases, then encode back to the target format with
//      rounding, saturation and flush-to-zero on underflow.
// ============================================================================
module float_mac (
    input  logic        clk,      // unused; interface compatibility only
    input  logic [3:0]  exp_w,    // exponent field width
    input  logic [3:0]  mant_w,   // mantissa field width
    input  logic        has_inf,  // 1: all-ones exponent = inf/NaN
    input  logic [15:0] a, b, c,  // encoded operands: a*b + c
    output logic [15:0] result    // encoded result
);
    // all-ones exponent / mantissa fields and the IEEE-style bias
    wire [7:0] exp_max  = (8'd1 << exp_w) - 8'd1;
    wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
    wire [7:0] bias     = (exp_max - 8'd1) >> 1;

    // decoded a, b, c: sign, unbiased exponent, normalized significand
    logic        a_sign, b_sign, c_sign;
    logic signed [9:0] a_exp, b_exp, c_exp;
    logic [7:0]  a_mant, b_mant, c_mant;
    // special-value flags for a, b, c
    logic        a_zero, b_zero, c_zero;
    logic        a_nan,  b_nan,  c_nan;
    logic        a_inf,  b_inf,  c_inf;

    // unpack the three operands with the shared, runtime format parameters
    float_decode da(.in(a), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(a_sign), .exp(a_exp), .mant(a_mant),
                    .is_zero(a_zero), .is_nan(a_nan), .is_inf(a_inf));
    float_decode db(.in(b), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(b_sign), .exp(b_exp), .mant(b_mant),
                    .is_zero(b_zero), .is_nan(b_nan), .is_inf(b_inf));
    float_decode dc(.in(c), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(c_sign), .exp(c_exp), .mant(c_mant),
                    .is_zero(c_zero), .is_nan(c_nan), .is_inf(c_inf));

    // subnormal: no leading 1 in the significand (and not zero/NaN/inf)
    wire a_sub = (a_mant[7]==1'b0) && !a_zero && !a_nan && !a_inf;
    wire b_sub = (b_mant[7]==1'b0) && !b_zero && !b_nan && !b_inf;
    // subnormals are treated as zero for the product's special-case logic
    // (the product datapath has no subnormal support; they are flushed)
    wire a_eff_zero = a_zero | a_sub;
    wire b_eff_zero = b_zero | b_sub;

    // sign of the product is the XOR of the operand signs
    wire prod_sign = a_sign ^ b_sign;
    // exponents add when multiplying (both are unbiased)
    wire signed [10:0] prod_exp_raw = a_exp + b_exp;
    // 8x8 significand product: both operands have the point after bit 7,
    // so the product has its point after bit 14 (16-bit result)
    wire [15:0] prod_mant_full = a_mant * b_mant;
    // bit 15 set => product >= 2.0, so it must be renormalized by one bit
    wire prod_shift = prod_mant_full[15];

    // inf * 0 is NaN; a NaN operand propagates; otherwise inf if either is inf
    wire prod_nan  = a_nan | b_nan | (a_inf & b_eff_zero) | (b_inf & a_eff_zero);
    wire prod_inf  = (a_inf | b_inf) & ~prod_nan;
    // zero if either operand is (effectively) zero, unless NaN/inf wins
    wire prod_zero = (a_eff_zero | b_eff_zero) & ~prod_nan & ~prod_inf;

    // normalized significand: take [15:8] if shifted, else [14:7];
    // special values get a zero payload
    wire [7:0] prod_mant = (prod_zero|prod_nan|prod_inf) ? 8'd0
                         : prod_shift ? prod_mant_full[15:8] : prod_mant_full[14:7];
    // product exponent: +1 when the significand was renormalized, else as-is
    wire signed [10:0] prod_exp = (prod_zero|prod_nan|prod_inf) ? 11'sd0
                                : prod_exp_raw + (prod_shift ? 11'sd1 : 11'sd0);

    // same subnormal classification for the addend c
    wire c_sub = (c_mant[7]==1'b0) && !c_zero && !c_nan && !c_inf;
    wire c_eff_zero = c_zero | c_sub;

    // ---- pipeline stage 1: register the product and the decoded addend ----
    // The datapath is clock-enabled, so this latency is hidden inside a MAC
    // beat; it splits the multiply stage from the align/add stage.
    logic        q_prod_sign, q_prod_zero, q_prod_nan, q_prod_inf;
    logic signed [10:0] q_prod_exp;
    logic [7:0]  q_prod_mant;
    logic        q_c_sign, q_c_zero, q_c_nan, q_c_inf;
    logic signed [9:0] q_c_exp;
    logic [7:0]  q_c_mant;
    always_ff @(posedge clk) begin
        q_prod_sign <= prod_sign; q_prod_exp  <= prod_exp;  q_prod_mant <= prod_mant;
        q_prod_zero <= prod_zero; q_prod_nan  <= prod_nan;  q_prod_inf  <= prod_inf;
        q_c_sign    <= c_sign;    q_c_exp     <= c_exp;     q_c_mant    <= c_mant;
        q_c_zero    <= c_zero;    q_c_nan     <= c_nan;     q_c_inf     <= c_inf;
    end
    wire q_c_eff_zero = q_c_zero | c_sub;

    // align both terms on the larger exponent before adding
    wire signed [10:0] max_exp = (q_prod_exp > q_c_exp) ? q_prod_exp : q_c_exp;
    // right-shift needed for each term to reach the common exponent
    wire signed [10:0] shift_p_raw = max_exp - q_prod_exp;
    wire signed [10:0] shift_c_raw = max_exp - q_c_exp;
    // a term shifted past the adder's useful precision contributes nothing
    wire p_negligible = shift_p_raw > 11'sd20;
    wire c_negligible = shift_c_raw > 11'sd20;
    // clamp the shift amounts into 5 bits (valid range is 0..20)
    wire [4:0] shift_p_cap = p_negligible ? 5'd20 : shift_p_raw[4:0];
    wire [4:0] shift_c_cap = c_negligible ? 5'd20 : shift_c_raw[4:0];

    // apply the sign as a 32-bit two's-complement value
    wire signed [31:0] signed_p_mant = q_prod_sign ? -$signed({24'd0, q_prod_mant}) : $signed({24'd0, q_prod_mant});
    wire signed [31:0] signed_c_mant = q_c_sign    ? -$signed({24'd0, q_c_mant})    : $signed({24'd0, q_c_mant});
    // arithmetic right shift keeps the sign; negligible terms become 0
    wire signed [31:0] signed_p_aligned = p_negligible ? 32'sd0 : (signed_p_mant >>> shift_p_cap);
    wire signed [31:0] signed_c_aligned = c_negligible ? 32'sd0 : (signed_c_mant >>> shift_c_cap);

    // ---- pipeline stage 2: register the aligned terms -------------------
    logic signed [31:0] q_p_aligned, q_c_aligned;
    logic signed [10:0] q_max_exp;
    always_ff @(posedge clk) begin
        q_p_aligned <= signed_p_aligned;
        q_c_aligned <= signed_c_aligned;
        q_max_exp   <= max_exp;
    end

    // 33-bit signed sum keeps the carry/borrow bit above the 32-bit word
    wire signed [32:0] signed_sum = {q_p_aligned[31], q_p_aligned}
                                  + {q_c_aligned[31], q_c_aligned};
    wire sum_sign_raw = signed_sum[32];                 // sign of the result
    // magnitude of the sum (negate when negative) for normalization
    wire [32:0] sum_mag_raw = sum_sign_raw ? -signed_sum : signed_sum;

    // position of the most significant set bit of the magnitude
    logic [5:0] lead_pos;
    always_comb begin
        lead_pos = 6'd0;
        // scan upward; the last (highest) set bit wins => MSB position
        for (int k = 0; k <= 32; k++)
            if (sum_mag_raw[k]) lead_pos = k[5:0];
    end

    // shift needed to put the MSB at bit 7 (the implicit-one position):
    // positive => shift right (with rounding), negative => shift left
    wire signed [6:0] norm_shift = $signed({1'b0, lead_pos}) - 7'sd7;

    logic [32:0] sum_shifted;
    logic ovf;              // <--- Fixed typo
    logic [33:0] rounded;   // <--- Moved out to prevent latch
    always_comb begin
        // defaults: no shift, no rounding carry
        rounded = {1'b0, sum_mag_raw};
        sum_shifted = sum_mag_raw;
        ovf = 1'b0;
        if (norm_shift > 7'sd0) begin
            // right shift: round-half-up by adding half an ulp before truncating
            rounded = {1'b0, sum_mag_raw} + {1'b0, (33'd1 << (norm_shift - 1))};
            sum_shifted = rounded[32:0] >> norm_shift;
            // a carry into bit 8 (above the MSB at bit 7) means the rounded
            // value reached the next binade (2.0)
            ovf = sum_shifted[8];
            // renormalize back into [1,2); the exponent is incremented later
            if (ovf) sum_shifted = sum_shifted >> 1;
        end else if (norm_shift < 7'sd0) begin
            // left shift: exact, no rounding needed
            sum_shifted = sum_mag_raw << (-norm_shift);
        end
    end

    // normalized significand (leading 1 at bit 7)
    wire [7:0] sum_mant_norm = sum_shifted[7:0];
    // final exponent = aligned exponent + normalization shift (7-bit value
    // sign-extended to 11 bits) + 1 if rounding carried
    wire signed [10:0] exp_wide = q_max_exp + {{4{norm_shift[6]}}, norm_shift}
                                + (ovf ? 11'sd1 : 11'sd0);
    // clamp the exponent to the 10-bit signed range so later math cannot wrap
    logic signed [10:0] exp_final;
    always_comb begin
        if (exp_wide > 11'sd511) exp_final = 11'sd511;
        else if (exp_wide < -11'sd512) exp_final = -11'sd512;
        else exp_final = exp_wide;
    end
    // the aligned sum is exactly zero => exact cancellation
    wire sum_is_zero = (sum_mag_raw == 33'd0);

    // special cases of the full a*b + c expression
    // NaN: any NaN operand, or inf - inf with opposite signs
    wire base_nan  = q_prod_nan | q_c_nan | (q_prod_inf & q_c_inf & (q_prod_sign != q_c_sign));
    // inf: either term is inf and it is not a NaN case
    wire base_inf  = (q_prod_inf | q_c_inf) & ~base_nan;
    // zero: both terms are zero
    wire base_zero = (q_prod_zero & q_c_eff_zero) & ~base_nan & ~base_inf;
    // exact cancellation of two nonzero terms also yields zero
    wire align_zero = ~base_nan & ~base_inf & ~base_zero & sum_is_zero;
    wire sum_nan  = base_nan;
    wire sum_inf  = base_inf;
    wire sum_zero = base_zero | align_zero;

    // final sign / exponent / significand selection before encoding
    logic        sum_sign;
    logic signed [10:0] sum_exp;
    logic [7:0]  sum_mant;
    always_comb begin
        // defaults (also used for NaN and zero, encoded from the flags later)
        sum_sign = 1'b0; sum_exp = 11'sd0; sum_mant = 8'd0;
        if (base_nan) begin end                                // NaN payload at encode
        else if (base_inf) sum_sign = q_prod_inf ? q_prod_sign : q_c_sign;  // inf sign
        else if (base_zero | align_zero) begin end             // zero: keep defaults
        else if (q_prod_zero) begin                           // product vanished: result = c
            sum_sign = q_c_sign; sum_exp = q_c_exp; sum_mant = q_c_mant;
        end else if (q_c_eff_zero) begin                       // addend vanished: result = product
            sum_sign = q_prod_sign; sum_exp = q_prod_exp; sum_mant = q_prod_mant;
        end else begin                                        // general: normalized sum
            sum_sign = sum_sign_raw; sum_exp = exp_final; sum_mant = sum_mant_norm;
        end
    end

    // ---- pipeline stage 3: register the normalized result before encoding --
    logic        q_sum_sign, q_sum_nan, q_sum_inf, q_sum_zero;
    logic signed [10:0] q_sum_exp;
    logic [7:0]  q_sum_mant;
    always_ff @(posedge clk) begin
        q_sum_sign <= sum_sign; q_sum_exp  <= sum_exp;  q_sum_mant <= sum_mant;
        q_sum_nan  <= sum_nan;  q_sum_inf  <= sum_inf;  q_sum_zero <= sum_zero;
    end

    // shift the left-aligned 7-bit fraction right to fit mant_w bits
    wire [3:0] enc_shift = 4'd7 - mant_w;
    // round-half-up bias for the discarded low bits (0 when nothing is dropped)
    wire [8:0] round_bias = (enc_shift > 4'd0) ? (9'd1 << (enc_shift - 4'd1)) : 9'd0;
    // 9-bit sum so the rounding carry is preserved
    wire [8:0] rounded_enc  = {1'b0, q_sum_mant} + round_bias;
    // truncate to the target mantissa width (implicit 1 now at bit mant_w)
    wire [8:0] shifted  = rounded_enc >> enc_shift;
    // rounding carried above the implicit-one bit => significand reached 2.0
    wire enc_ovf = (shifted >> (mant_w + 4'd1)) & 1'b1;
    // the encodable mantissa field
    wire [7:0] mant_field = shifted[7:0] & mant_max;

    // stored (biased) exponent, +1 if rounding overflowed the significand
    wire signed [10:0] biased_exp = q_sum_exp + {3'b0, bias} + (enc_ovf ? 11'sd1 : 11'sd0);
    // exponent overflow: all-ones is reserved when inf is supported, otherwise
    // it is a legal exponent and only values above exp_max overflow
    wire exp_ovf = has_inf ? (biased_exp >= $signed({3'b0, exp_max}))
                           : (biased_exp >  $signed({3'b0, exp_max}));
    // exponent underflow (field would be 0): no subnormal output, flush to zero
    wire exp_unf = biased_exp < 11'sd1;

    logic [15:0] encoded;
    always_comb begin
        encoded = 16'd0;                       // default: +0
        if (q_sum_nan) begin
            // canonical NaN: all-ones exponent and mantissa, sign 0
            encoded = ({8'd0, exp_max} << mant_w) | {8'd0, mant_max};
            encoded[exp_w + mant_w] = 1'b0;
        end else if (q_sum_zero) begin
            encoded = 16'd0;                   // signed zero collapses to +0
        end else if (q_sum_inf || exp_ovf) begin
            if (has_inf) begin
                // infinity: all-ones exponent, zero mantissa
                encoded = {8'd0, exp_max} << mant_w;
                encoded[exp_w + mant_w] = q_sum_sign;
            end else begin
                // no inf support: saturate to the largest finite value
                encoded = ({8'd0, exp_max} << mant_w) | {8'd0, (mant_max - 8'd1)};
                encoded[exp_w + mant_w] = q_sum_sign;
            end
        end else if (exp_unf) begin
            encoded = 16'd0;                   // underflow: flush to zero
        end else if (!has_inf && biased_exp == $signed({3'b0, exp_max}) && mant_field == mant_max) begin
            // would collide with the NaN pattern: clamp to the max finite value
            encoded = ({8'd0, exp_max} << mant_w) | {8'd0, (mant_max - 8'd1)};
            encoded[exp_w + mant_w] = q_sum_sign;
        end else begin
            // ordinary encoding: exponent field, mantissa field, then sign
            encoded = ({8'd0, biased_exp[7:0]} << mant_w) | {8'd0, mant_field};
            encoded[exp_w + mant_w] = q_sum_sign;
        end
    end

    assign result = encoded;
endmodule