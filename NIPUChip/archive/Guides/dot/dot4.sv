module dot4 (
    input  logic        clk, rst_n, start,
    input  logic        is_float,
    input  logic [4:0]  int_width,
    input  logic [3:0]  exp_w, mant_w,
    input  logic        has_inf,
    input  logic signed [15:0] a0, a1, a2, a3,
    input  logic signed [15:0] b0, b1, b2, b3,
    output logic signed [15:0] result,
    output logic        done
);
    logic [1:0]  cycle;
    logic signed [15:0] a_sel, b_sel;
    logic        running, done_reg;

    always_comb begin
        case (cycle)
            2'd0:    begin a_sel = a0; b_sel = b0; end
            2'd1:    begin a_sel = a1; b_sel = b1; end
            2'd2:    begin a_sel = a2; b_sel = b2; end
            default: begin a_sel = a3; b_sel = b3; end
        endcase
    end

    logic signed [31:0] int_acc, int_result_wide;
    logic signed [15:0] float_acc, float_result;

    int_mac imac(
        .clk(clk), .int_width(int_width),
        .a(a_sel), .b(b_sel), .c(int_acc),
        .result(int_result_wide)
    );
    float_mac fmac(
        .clk(clk), .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
        .a(a_sel), .b(b_sel), .c(float_acc),
        .result(float_result)
    );

    // Saturation happens only here — at the output store
    logic signed [15:0] int_sat;
    assign int_sat = (int_acc > 32'sd32767)  ? 16'sd32767  :
                     (int_acc < -32'sd32768) ? -16'sd32768 :
                     int_acc[15:0];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cycle     <= 2'd0;
            int_acc   <= 32'sd0;
            float_acc <= 16'sd0;
            running   <= 1'b0;
            done_reg  <= 1'b0;
        end else begin
            done_reg <= running && (cycle == 2'd3);
            if (start && !running) begin
                running   <= 1'b1;
                cycle     <= 2'd0;
                int_acc   <= 32'sd0;
                float_acc <= 16'sd0;
            end else if (running) begin
                int_acc   <= int_result_wide;
                float_acc <= float_result;
                if (cycle == 2'd3) running <= 1'b0;
                else               cycle   <= cycle + 2'd1;
            end
        end
    end

    assign result = is_float ? float_acc : int_sat;
    assign done   = done_reg;
endmodule