module systolic_top (
    input  logic        clk, rst_n,
    input  logic        host_we,
    input  logic        host_sel,
    input  logic [3:0]  host_addr,
    input  logic [15:0] host_wdata,
    input  logic        start,
    input  logic        is_float,
    input  logic [4:0]  int_width,
    input  logic [3:0]  exp_w, mant_w,
    input  logic        has_inf,
    output logic [511:0] c_mem,
    output logic [31:0] skip_total,
    output logic        done
);
    logic [15:0] a_mem [0:15];
    logic [15:0] b_mem [0:15];
    logic [31:0] c_reg [0:15];

    always_ff @(posedge clk) begin
        if (host_we) begin
            if (!host_sel) a_mem[host_addr] <= host_wdata;
            else           b_mem[host_addr] <= host_wdata;
        end
    end

    typedef enum logic [2:0] {IDLE, CLEAR, STREAM, WAIT_DONE, WRITE_OUT} state_t;
    state_t state;
    logic [1:0] stream_cnt;

    logic [63:0] a_in, b_in;
    logic [3:0]  a_valid, b_valid;
    logic        array_start;
    logic [511:0] array_c_out;
    logic        array_done;
    logic [4:0]  skip_count;

    systolic_4x4 array (
        .clk(clk), .rst_n(rst_n), .start(array_start),
        .is_float(is_float), .int_width(int_width),
        .exp_w(exp_w), .mant_w(mant_w), .has_inf(has_inf),
        .a_in(a_in), .a_valid(a_valid),
        .b_in(b_in), .b_valid(b_valid),
        .c_out(array_c_out), .done(array_done),
        .skip_count(skip_count)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            stream_cnt <= 0;
            array_start <= 0;
        end else begin
            case (state)
                IDLE: if (start) begin
                    state <= CLEAR;
                    array_start <= 1;
                end
                CLEAR: begin
                    array_start <= 0;
                    state <= STREAM;
                    stream_cnt <= 0;
                end
                STREAM: begin
                    stream_cnt <= stream_cnt + 1;
                    if (stream_cnt == 3) state <= WAIT_DONE;
                end
                WAIT_DONE: if (array_done) state <= WRITE_OUT;
                WRITE_OUT: state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end

    always_comb begin
        a_in = 64'd0; b_in = 64'd0; a_valid = 4'd0; b_valid = 4'd0;
        if (state == STREAM) begin
            a_valid = 4'b1111; b_valid = 4'b1111;
            a_in = {a_mem[3*4 + stream_cnt], a_mem[2*4 + stream_cnt],
                    a_mem[1*4 + stream_cnt], a_mem[0*4 + stream_cnt]};
            b_in = {b_mem[stream_cnt*4 + 3], b_mem[stream_cnt*4 + 2],
                    b_mem[stream_cnt*4 + 1], b_mem[stream_cnt*4 + 0]};
        end
    end

    always_ff @(posedge clk) begin
        if (state == WRITE_OUT) begin
            for (int k = 0; k < 16; k++) c_reg[k] <= array_c_out[k*32 +: 32];
        end
    end

    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : C_PACK
            assign c_mem[g*32 +: 32] = c_reg[g];
        end
    endgenerate

    // ---- Skip counter ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)                skip_total <= 32'd0;
        else if (start)            skip_total <= 32'd0;
        else if (state != IDLE)    skip_total <= skip_total + {27'd0, skip_count};
    end

    assign done = (state == WRITE_OUT);
endmodule