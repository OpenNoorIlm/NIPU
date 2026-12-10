module systolic_4x4 (
    input  logic        clk, rst_n,
    input  logic        start,
    input  logic        is_float,
    input  logic [4:0]  int_width,
    input  logic [3:0]  exp_w, mant_w,
    input  logic        has_inf,
    input  logic [63:0] a_in,
    input  logic [3:0]  a_valid,
    input  logic [63:0] b_in,
    input  logic [3:0]  b_valid,
    output logic [511:0] c_out,
    output logic        done,
    output logic [4:0]  skip_count
);
    // ---- Skew ----
    logic signed [15:0] a_row [0:3], b_col [0:3];
    logic               av_row [0:3], bv_col [0:3];

    assign a_row[0]=a_in[15:0];  assign av_row[0]=a_valid[0];
    assign a_row[1]=a_in[31:16]; assign av_row[1]=a_valid[1];
    assign a_row[2]=a_in[47:32]; assign av_row[2]=a_valid[2];
    assign a_row[3]=a_in[63:48]; assign av_row[3]=a_valid[3];
    assign b_col[0]=b_in[15:0];  assign bv_col[0]=b_valid[0];
    assign b_col[1]=b_in[31:16]; assign bv_col[1]=b_valid[1];
    assign b_col[2]=b_in[47:32]; assign bv_col[2]=b_valid[2];
    assign b_col[3]=b_in[63:48]; assign bv_col[3]=b_valid[3];

    logic signed [15:0] a_r1_d1, a_r2_d1, a_r2_d2, a_r3_d1, a_r3_d2, a_r3_d3;
    logic               av_r1_d1, av_r2_d1, av_r2_d2, av_r3_d1, av_r3_d2, av_r3_d3;
    logic signed [15:0] b_c1_d1, b_c2_d1, b_c2_d2, b_c3_d1, b_c3_d2, b_c3_d3;
    logic               bv_c1_d1, bv_c2_d1, bv_c2_d2, bv_c3_d1, bv_c3_d2, bv_c3_d3;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_r1_d1<=0; a_r2_d1<=0; a_r2_d2<=0;
            a_r3_d1<=0; a_r3_d2<=0; a_r3_d3<=0;
            av_r1_d1<=0; av_r2_d1<=0; av_r2_d2<=0;
            av_r3_d1<=0; av_r3_d2<=0; av_r3_d3<=0;
            b_c1_d1<=0; b_c2_d1<=0; b_c2_d2<=0;
            b_c3_d1<=0; b_c3_d2<=0; b_c3_d3<=0;
            bv_c1_d1<=0; bv_c2_d1<=0; bv_c2_d2<=0;
            bv_c3_d1<=0; bv_c3_d2<=0; bv_c3_d3<=0;
        end else begin
            a_r1_d1<=a_row[1]; av_r1_d1<=av_row[1];
            a_r2_d1<=a_row[2]; av_r2_d1<=av_row[2];
            a_r2_d2<=a_r2_d1;  av_r2_d2<=av_r2_d1;
            a_r3_d1<=a_row[3]; av_r3_d1<=av_row[3];
            a_r3_d2<=a_r3_d1;  av_r3_d2<=av_r3_d1;
            a_r3_d3<=a_r3_d2;  av_r3_d3<=av_r3_d2;
            b_c1_d1<=b_col[1]; bv_c1_d1<=bv_col[1];
            b_c2_d1<=b_col[2]; bv_c2_d1<=bv_col[2];
            b_c2_d2<=b_c2_d1;  bv_c2_d2<=bv_c2_d1;
            b_c3_d1<=b_col[3]; bv_c3_d1<=bv_col[3];
            b_c3_d2<=b_c3_d1;  bv_c3_d2<=bv_c3_d1;
            b_c3_d3<=b_c3_d2;  bv_c3_d3<=bv_c3_d2;
        end
    end

    logic signed [15:0] a_skewed [0:3], b_skewed [0:3];
    logic               av_skewed [0:3], bv_skewed [0:3];
    assign a_skewed[0]=a_row[0]; assign av_skewed[0]=av_row[0];
    assign a_skewed[1]=a_r1_d1;  assign av_skewed[1]=av_r1_d1;
    assign a_skewed[2]=a_r2_d2;  assign av_skewed[2]=av_r2_d2;
    assign a_skewed[3]=a_r3_d3;  assign av_skewed[3]=av_r3_d3;
    assign b_skewed[0]=b_col[0]; assign bv_skewed[0]=bv_col[0];
    assign b_skewed[1]=b_c1_d1;  assign bv_skewed[1]=bv_c1_d1;
    assign b_skewed[2]=b_c2_d2;  assign bv_skewed[2]=bv_c2_d2;
    assign b_skewed[3]=b_c3_d3;  assign bv_skewed[3]=bv_c3_d3;

    // ---- PE grid ----
    logic signed [15:0] a_horiz [0:3][0:3], b_vert [0:3][0:3];
    logic               av_horiz [0:3][0:3], bv_vert [0:3][0:3];

    assign a_horiz[0][0]=a_skewed[0]; assign av_horiz[0][0]=av_skewed[0];
    assign a_horiz[1][0]=a_skewed[1]; assign av_horiz[1][0]=av_skewed[1];
    assign a_horiz[2][0]=a_skewed[2]; assign av_horiz[2][0]=av_skewed[2];
    assign a_horiz[3][0]=a_skewed[3]; assign av_horiz[3][0]=av_skewed[3];
    assign b_vert[0][0]=b_skewed[0]; assign bv_vert[0][0]=bv_skewed[0];
    assign b_vert[0][1]=b_skewed[1]; assign bv_vert[0][1]=bv_skewed[1];
    assign b_vert[0][2]=b_skewed[2]; assign bv_vert[0][2]=bv_skewed[2];
    assign b_vert[0][3]=b_skewed[3]; assign bv_vert[0][3]=bv_skewed[3];

    logic signed [31:0] c_pe [0:3][0:3];
    wire  [15:0]        skip_flags;

    genvar gi, gj;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : ROW
            for (gj = 0; gj < 4; gj = gj + 1) begin : COL
                logic signed [15:0] a_o, b_o;
                logic av_o, bv_o;
                pe pe_inst(
                    .clk(clk), .rst_n(rst_n),
                    .is_float(is_float), .int_width(int_width),
                    .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
                    .clear(start),
                    .a_valid(av_horiz[gi][gj]), .b_valid(bv_vert[gi][gj]),
                    .a_in(a_horiz[gi][gj]),     .b_in(b_vert[gi][gj]),
                    .a_valid_out(av_o), .b_valid_out(bv_o),
                    .a_out(a_o), .b_out(b_o),
                    .acc(c_pe[gi][gj]),
                    .skipped(skip_flags[gi*4 + gj])
                );
                if (gj < 3) begin
                    assign a_horiz[gi][gj+1] = a_o;
                    assign av_horiz[gi][gj+1] = av_o;
                end
                if (gi < 3) begin
                    assign b_vert[gi+1][gj] = b_o;
                    assign bv_vert[gi+1][gj] = bv_o;
                end
            end
        end
    endgenerate

    genvar gk;
    generate
        for (gk = 0; gk < 16; gk = gk + 1) begin : COUT
            assign c_out[gk*32 +: 32] = c_pe[gk/4][gk%4];
        end
    endgenerate

    // ---- Aggregate skips ----
    wire [31:0] skip_cnt_full;
    assign skip_cnt_full = $countones(skip_flags);
    assign skip_count    = skip_cnt_full[4:0];

    // ---- Done counter ----
    logic [3:0] cnt;
    logic       active, done_reg;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt<=0; active<=0; done_reg<=0;
        end else if (start) begin
            cnt<=0; active<=1; done_reg<=0;
        end else if (active) begin
            cnt <= cnt + 4'd1;
            if (cnt == 4'd9) begin
                done_reg <= 1'b1;
                active   <= 1'b0;
            end
        end else begin
            done_reg <= 1'b0;
        end
    end
    assign done = done_reg;
endmodule