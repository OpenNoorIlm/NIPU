module network #(
    parameter bit USE_FLOAT = 1'b0
)(
    input  logic        clk, rst_n,
    input  logic [15:0] cfg,
    input  logic        host_we, host_sel,
    input  logic [3:0]  host_addr,
    input  logic [15:0] host_wdata,
    input  logic        start,
    output logic [511:0] c_mem,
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

    logic [1:0] row;
    logic load_comp;
    logic comp_valid, comp_done;
    logic signed [15:0] comp_val;
    logic [1:0] comp_idx;

    // Only 1 compressor, re-used for each row
    compressor4 comp (
        .clk(clk), .rst_n(rst_n), .load(load_comp),
        .v0(a_mem[row*4 + 0]), .v1(a_mem[row*4 + 1]),
        .v2(a_mem[row*4 + 2]), .v3(a_mem[row*4 + 3]),
        .out_val(comp_val),
        .out_idx(comp_idx),
        .out_valid(comp_valid),
        .done(comp_done)
    );

    logic clear_mac;
    logic signed [31:0] mac_acc [0:3];

    // Only 4 MACs (one for each column)
    genvar pj;
    generate
        for (pj = 0; pj < 4; pj++) begin : MAC_COL
            mac #(.USE_FLOAT(USE_FLOAT)) m (
                .clk(clk), .rst_n(rst_n), .clear(clear_mac),
                .cfg(cfg),
                .a_val(comp_val),
                .a_idx(comp_idx),
                .a_valid(comp_valid),
                .b0(b_mem[0*4 + pj]),
                .b1(b_mem[1*4 + pj]),
                .b2(b_mem[2*4 + pj]),
                .b3(b_mem[3*4 + pj]),
                .acc(mac_acc[pj])
            );
        end
    endgenerate

    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : C_PACK
            assign c_mem[g*32 +: 32] = c_reg[g];
        end
    endgenerate

    typedef enum logic [2:0] {IDLE, LOAD_C, RUN, LATCH_ROW, DONE} state_t;
    state_t state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            row <= 0;
            load_comp <= 0;
            clear_mac <= 1;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        row <= 0;
                        load_comp <= 1;
                        clear_mac <= 1;
                        state <= LOAD_C;
                    end
                end
                LOAD_C: begin
                    load_comp <= 0;
                    clear_mac <= 0;
                    state <= RUN;
                end
                RUN: begin
                    if (comp_done) begin
                        state <= LATCH_ROW;
                    end
                end
                LATCH_ROW: begin
                    c_reg[row*4 + 0] <= mac_acc[0];
                    c_reg[row*4 + 1] <= mac_acc[1];
                    c_reg[row*4 + 2] <= mac_acc[2];
                    c_reg[row*4 + 3] <= mac_acc[3];

                    if (row == 2'd3) begin
                        state <= DONE;
                    end else begin
                        row <= row + 2'd1;
                        load_comp <= 1;
                        clear_mac <= 1;
                        state <= LOAD_C;
                    end
                end
                DONE: begin
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end

    assign done = (state == DONE);
endmodule
