module float_decode (
    input  logic [15:0] in,
    input  logic [3:0]  exp_w,
    input  logic [3:0]  mant_w,
    input  logic        has_inf,
    output logic        sign,
    output logic signed [9:0] exp,
    output logic [7:0]  mant,
    output logic        is_zero, is_nan, is_inf
);
    wire [7:0] exp_max  = (8'd1 << exp_w) - 8'd1;
    wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
    wire [7:0] bias     = (exp_max - 8'd1) >> 1;
    wire signed [9:0] SE = 10'sd1 - $signed({2'b0, bias});

    wire [15:0] shifted    = in >> mant_w;
    wire [7:0]  exp_field  = shifted[7:0] & exp_max;
    wire [7:0]  mant_field = in[7:0] & mant_max;
    wire        sign_bit   = in[exp_w + mant_w];
    wire [7:0]  mant_shifted = mant_field << (7 - mant_w);

    assign sign = sign_bit;

    always_comb begin
        exp = 10'sd0; mant = 8'd0;
        is_zero = 0; is_nan = 0; is_inf = 0;
        if (exp_field == exp_max) begin
            if (has_inf) begin
                if (mant_field == 8'd0) is_inf = 1'b1;
                else                    is_nan = 1'b1;
            end else begin
                if (mant_field == mant_max) is_nan = 1'b1;
                else begin
                    exp  = $signed({2'b0, exp_field}) - $signed({2'b0, bias});
                    mant = {1'b1, mant_shifted[6:0]};
                end
            end
        end else if (exp_field == 8'd0) begin
            if (mant_field == 8'd0) is_zero = 1'b1;
            else begin
                exp  = SE;
                mant = {1'b0, mant_shifted[6:0]};
            end
        end else begin
            exp  = $signed({2'b0, exp_field}) - $signed({2'b0, bias});
            mant = {1'b1, mant_shifted[6:0]};
        end
    end
endmodule

module float_mac (
    input  logic        clk,
    input  logic [3:0]  exp_w,
    input  logic [3:0]  mant_w,
    input  logic        has_inf,
    input  logic [15:0] a, b, c,
    output logic [15:0] result
);
    wire [7:0] exp_max  = (8'd1 << exp_w) - 8'd1;
    wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
    wire [7:0] bias     = (exp_max - 8'd1) >> 1;

    logic        a_sign, b_sign, c_sign;
    logic signed [9:0] a_exp, b_exp, c_exp;
    logic [7:0]  a_mant, b_mant, c_mant;
    logic        a_zero, b_zero, c_zero;
    logic        a_nan,  b_nan,  c_nan;
    logic        a_inf,  b_inf,  c_inf;

    float_decode da(.in(a), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(a_sign), .exp(a_exp), .mant(a_mant),
                    .is_zero(a_zero), .is_nan(a_nan), .is_inf(a_inf));
    float_decode db(.in(b), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(b_sign), .exp(b_exp), .mant(b_mant),
                    .is_zero(b_zero), .is_nan(b_nan), .is_inf(b_inf));
    float_decode dc(.in(c), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .sign(c_sign), .exp(c_exp), .mant(c_mant),
                    .is_zero(c_zero), .is_nan(c_nan), .is_inf(c_inf));

    wire a_sub = (a_mant[7]==1'b0) && !a_zero && !a_nan && !a_inf;
    wire b_sub = (b_mant[7]==1'b0) && !b_zero && !b_nan && !b_inf;
    wire a_eff_zero = a_zero | a_sub;
    wire b_eff_zero = b_zero | b_sub;

    wire prod_sign = a_sign ^ b_sign;
    wire signed [10:0] prod_exp_raw = a_exp + b_exp;
    wire [15:0] prod_mant_full = a_mant * b_mant;
    wire prod_shift = prod_mant_full[15];

    wire prod_nan  = a_nan | b_nan | (a_inf & b_eff_zero) | (b_inf & a_eff_zero);
    wire prod_inf  = (a_inf | b_inf) & ~prod_nan;
    wire prod_zero = (a_eff_zero | b_eff_zero) & ~prod_nan & ~prod_inf;

    wire [7:0] prod_mant = (prod_zero|prod_nan|prod_inf) ? 8'd0
                         : prod_shift ? prod_mant_full[15:8] : prod_mant_full[14:7];
    wire signed [10:0] prod_exp = (prod_zero|prod_nan|prod_inf) ? 11'sd0
                                : prod_exp_raw + (prod_shift ? 11'sd1 : 11'sd0);

    wire c_sub = (c_mant[7]==1'b0) && !c_zero && !c_nan && !c_inf;
    wire c_eff_zero = c_zero | c_sub;

    wire signed [10:0] max_exp = (prod_exp > c_exp) ? prod_exp : c_exp;
    wire signed [10:0] shift_p_raw = max_exp - prod_exp;
    wire signed [10:0] shift_c_raw = max_exp - c_exp;
    wire p_negligible = shift_p_raw > 11'sd20;
    wire c_negligible = shift_c_raw > 11'sd20;
    wire [4:0] shift_p_cap = p_negligible ? 5'd20 : shift_p_raw[4:0];
    wire [4:0] shift_c_cap = c_negligible ? 5'd20 : shift_c_raw[4:0];

    wire signed [31:0] signed_p_mant = prod_sign ? -$signed({24'd0, prod_mant}) : $signed({24'd0, prod_mant});
    wire signed [31:0] signed_c_mant = c_sign    ? -$signed({24'd0, c_mant})    : $signed({24'd0, c_mant});
    wire signed [31:0] signed_p_aligned = p_negligible ? 32'sd0 : (signed_p_mant >>> shift_p_cap);
    wire signed [31:0] signed_c_aligned = c_negligible ? 32'sd0 : (signed_c_mant >>> shift_c_cap);

    wire signed [32:0] signed_sum = {signed_p_aligned[31], signed_p_aligned}
                                  + {signed_c_aligned[31], signed_c_aligned};
    wire sum_sign_raw = signed_sum[32];
    wire [32:0] sum_mag_raw = sum_sign_raw ? -signed_sum : signed_sum;

    logic [5:0] lead_pos;
    always_comb begin
        lead_pos = 6'd0;
        for (int k = 0; k <= 32; k++)
            if (sum_mag_raw[k]) lead_pos = k[5:0];
    end

    wire signed [6:0] norm_shift = $signed({1'b0, lead_pos}) - 7'sd7;

    logic [32:0] sum_shifted;
    logic ovf;              // <--- Fixed typo
    logic [33:0] rounded;   // <--- Moved out to prevent latch
    always_comb begin
        rounded = {1'b0, sum_mag_raw};
        sum_shifted = sum_mag_raw;
        ovf = 1'b0;
        if (norm_shift > 7'sd0) begin
            rounded = {1'b0, sum_mag_raw} + {1'b0, (33'd1 << (norm_shift - 1))};
            sum_shifted = rounded[32:0] >> norm_shift;
            ovf = sum_shifted[8];
            if (ovf) sum_shifted = sum_shifted >> 1;
        end else if (norm_shift < 7'sd0) begin
            sum_shifted = sum_mag_raw << (-norm_shift);
        end
    end

    wire [7:0] sum_mant_norm = sum_shifted[7:0];
    wire signed [10:0] exp_wide = max_exp + {{4{norm_shift[6]}}, norm_shift}
                                + (ovf ? 11'sd1 : 11'sd0);
    logic signed [10:0] exp_final;
    always_comb begin
        if (exp_wide > 11'sd511) exp_final = 11'sd511;
        else if (exp_wide < -11'sd512) exp_final = -11'sd512;
        else exp_final = exp_wide;
    end
    wire sum_is_zero = (sum_mag_raw == 33'd0);

    wire base_nan  = prod_nan | c_nan | (prod_inf & c_inf & (prod_sign != c_sign));
    wire base_inf  = (prod_inf | c_inf) & ~base_nan;
    wire base_zero = (prod_zero & c_eff_zero) & ~base_nan & ~base_inf;
    wire align_zero = ~base_nan & ~base_inf & ~base_zero & sum_is_zero;
    wire sum_nan  = base_nan;
    wire sum_inf  = base_inf;
    wire sum_zero = base_zero | align_zero;

    logic        sum_sign;
    logic signed [10:0] sum_exp;
    logic [7:0]  sum_mant;
    always_comb begin
        sum_sign = 1'b0; sum_exp = 11'sd0; sum_mant = 8'd0;
        if (base_nan) begin end
        else if (base_inf) sum_sign = prod_inf ? prod_sign : c_sign;
        else if (base_zero | align_zero) begin end
        else if (prod_zero) begin
            sum_sign = c_sign; sum_exp = c_exp; sum_mant = c_mant;
        end else if (c_eff_zero) begin
            sum_sign = prod_sign; sum_exp = prod_exp; sum_mant = prod_mant;
        end else begin
            sum_sign = sum_sign_raw; sum_exp = exp_final; sum_mant = sum_mant_norm;
        end
    end

    wire [3:0] enc_shift = 4'd7 - mant_w;
    wire [8:0] round_bias = (enc_shift > 4'd0) ? (9'd1 << (enc_shift - 4'd1)) : 9'd0;
    wire [8:0] rounded_enc  = {1'b0, sum_mant} + round_bias;
    wire [8:0] shifted  = rounded_enc >> enc_shift;
    wire enc_ovf = (shifted >> (mant_w + 4'd1)) & 1'b1;
    wire [7:0] mant_field = shifted[7:0] & mant_max;

    wire signed [10:0] biased_exp = sum_exp + {3'b0, bias} + (enc_ovf ? 11'sd1 : 11'sd0);
    wire exp_ovf = has_inf ? (biased_exp >= $signed({3'b0, exp_max}))
                           : (biased_exp >  $signed({3'b0, exp_max}));
    wire exp_unf = biased_exp < 11'sd1;

    logic [15:0] encoded;
    always_comb begin
        encoded = 16'd0;
        if (sum_nan) begin
            encoded = ({8'd0, exp_max} << mant_w) | {8'd0, mant_max};
            encoded[exp_w + mant_w] = 1'b0;
        end else if (sum_zero) begin
            encoded = 16'd0;
        end else if (sum_inf || exp_ovf) begin
            if (has_inf) begin
                encoded = {8'd0, exp_max} << mant_w;
                encoded[exp_w + mant_w] = sum_sign;
            end else begin
                encoded = ({8'd0, exp_max} << mant_w) | {8'd0, (mant_max - 8'd1)};
                encoded[exp_w + mant_w] = sum_sign;
            end
        end else if (exp_unf) begin
            encoded = 16'd0;
        end else if (!has_inf && biased_exp == $signed({3'b0, exp_max}) && mant_field == mant_max) begin
            encoded = ({8'd0, exp_max} << mant_w) | {8'd0, (mant_max - 8'd1)};
            encoded[exp_w + mant_w] = sum_sign;
        end else begin
            encoded = ({8'd0, biased_exp[7:0]} << mant_w) | {8'd0, mant_field};
            encoded[exp_w + mant_w] = sum_sign;
        end
    end

    assign result = encoded;
endmodule