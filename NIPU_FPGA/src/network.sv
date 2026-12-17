module network #(
    parameter bit USE_FLOAT = 1'b0,
    parameter bit INT_EN    = 1'b1,
    parameter int FLOAT_ROWS = 4   // MAC rows built with the float path
)(
    input  logic        clk, rst_n,
    input  logic [15:0] cfg,
    input  logic        host_we, host_sel,
    input  logic [3:0]  host_addr,
    input  logic [15:0] host_wdata,
    input  logic        start,
    output logic [511:0] c_mem,
    output logic        done,
    // debug observability (on-chip probing via the UART read path)
    output logic [15:0] dbg_a0,
    output logic [15:0] dbg_b0,
    output logic [31:0] dbg_c0
);
    logic [15:0] a_mem [0:15];
    logic [15:0] b_mem [0:15];
    logic [31:0] c_reg [0:15];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 16; i++) begin
                a_mem[i] <= '0;
                b_mem[i] <= '0;
            end
        end else if (host_we) begin
            if (!host_sel) a_mem[host_addr] <= host_wdata;
            else           b_mem[host_addr] <= host_wdata;
        end
    end

    logic load;
    logic [3:0] comp_valid, comp_done;
    logic signed [15:0] comp_val [0:3];
    logic [1:0]  comp_idx [0:3];

    // MAC datapath clock enable: advances once every 16 cycles (6.25 MHz
    // effective). The float MAC's combinational path (~72 ns, 64 levels) is
    // far too deep for 100 MHz, while all interfaces stay at 100 MHz.
    // Declared before the instances that consume it.
    logic [3:0] div_cnt;
    logic       ce;
    logic       start_seen;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt <= 4'd0;
            ce      <= 1'b0;
        end else begin
            div_cnt <= div_cnt + 4'd1;
            ce      <= (div_cnt == 4'd15);
        end
    end

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi++) begin : COMP
            compressor4 comp (
                .clk(clk), .rst_n(rst_n), .ce(ce), .load(load),
                .v0(a_mem[gi*4 + 0]), .v1(a_mem[gi*4 + 1]),
                .v2(a_mem[gi*4 + 2]), .v3(a_mem[gi*4 + 3]),
                .out_val(comp_val[gi]),
                .out_idx(comp_idx[gi]),
                .out_valid(comp_valid[gi]),
                .done(comp_done[gi])
            );
        end
    endgenerate

    genvar pi, pj;
    generate
        for (pi = 0; pi < 4; pi++) begin : MAC_ROW
            for (pj = 0; pj < 4; pj++) begin : MAC_COL
                mac #(.USE_FLOAT(USE_FLOAT && (pi < FLOAT_ROWS)),
                      .USE_INT(INT_EN || (USE_FLOAT && (pi >= FLOAT_ROWS)))) m (
                    .clk(clk), .rst_n(rst_n), .clear(start), .ce(ce),
                    .cfg(cfg),
                    .a_val(comp_val[pi]),
                    .a_idx(comp_idx[pi]),
                    .a_valid(comp_valid[pi]),
                    .b0(b_mem[0*4 + pj]),
                    .b1(b_mem[1*4 + pj]),
                    .b2(b_mem[2*4 + pj]),
                    .b3(b_mem[3*4 + pj]),
                    .acc(c_reg[pi*4 + pj])
                );
            end
        end
    endgenerate

    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : C_PACK
            assign c_mem[g*32 +: 32] = c_reg[g];
        end
    endgenerate

    typedef enum logic [2:0] {IDLE, LOAD_C, RUN, LATCH_OUT, DONE} state_t;
    state_t state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            load  <= 0;
            start_seen <= 0;
        end else begin
            // start is a 1-cycle pulse at 100 MHz: latch it until a ce edge
            if (start) start_seen <= 1'b1;
            if (ce) begin
                case (state)
                    IDLE:      if (start_seen || start) begin start_seen <= 1'b0; state <= LOAD_C; load <= 1; end
                    LOAD_C:    begin load <= 0; state <= RUN; end
                    RUN:       if (&comp_done) state <= LATCH_OUT;
                    LATCH_OUT: state <= DONE;
                    DONE:      state <= IDLE;
                    default:   state <= IDLE;
                endcase
            end
        end
    end

    assign done = (state == DONE);

    assign dbg_a0 = a_mem[0];
    assign dbg_b0 = b_mem[0];
    assign dbg_c0 = c_reg[0];
endmodule
