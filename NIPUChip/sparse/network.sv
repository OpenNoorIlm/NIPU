// ============================================================================
// network.sv -- sparse (compressed-A) 4x4 MAC network
//
// Purpose
//   Multiply a 4x4 sparse matrix A by a 4x4 dense matrix B and keep the 16
//   products in a bank of 32-bit accumulators. A is stored row-wise in a_mem
//   (4 values per row); each row is compressed on the fly by a compressor4,
//   which streams only the non-zero values together with their column index.
//   Every MAC lane multiplies that value by the selected B element and adds
//   it into its accumulator. B is dense and lives in b_mem, addressed as
//   b_mem[group*4 + column], so column pj of group g is b_mem[g*4 + pj].
//
// Key inputs
//   clk/rst_n               100 MHz clock, active-low asynchronous reset
//   cfg                     datapath configuration, forwarded to every mac
//   host_we/sel/addr/wdata  host port that writes the A/B operand memories
//   start                   1-cycle pulse that clears accumulators and starts
// Key outputs
//   c_mem                   16 x 32-bit accumulators packed into 512 bits
//   done                    high while the FSM sits in DONE (end of a run)
//   dbg_a0/dbg_b0/dbg_c0     single-word taps for on-chip debug (UART path)
//
// Flow
//   The MAC lanes are clock-enabled every 32nd cycle (ce), because the float
//   MAC is a deep combinational chain. On a start pulse the FSM loads the
//   compressors (LOAD_C), lets them stream A (RUN) until all four report done,
//   then passes through LATCH_OUT and DONE before returning to IDLE.
// ============================================================================
module network #(
    parameter bit USE_FLOAT = 1'b0,          // 1: enable the float datapath in MAC rows
    parameter bit INT_EN    = 1'b1,          // 1: keep the integer datapath in every row
    parameter int FLOAT_ROWS = 4   // MAC rows built with the float path
)(
    input  logic        clk, rst_n,          // 100 MHz clock, async active-low reset
    input  logic [15:0] cfg,                 // [0] int/float sel, [4:1] int width, [8:5] exp width, [12:9] mant width, [13] has_inf, [14] binary read, [15] activation
    input  logic [127:0] act_param,          // activation table: 4 segments x {shift[3:0], offset[15:0]}
    input  logic        host_we, host_sel,   // host write strobe; host_sel selects A (0) or B (1) memory
    input  logic [3:0]  host_addr,           // 4-bit address into the 16-entry operand memories
    input  logic [15:0] host_wdata,          // 16-bit operand written by the host
    input  logic        start,               // 1-cycle start pulse (100 MHz domain)
    output logic [511:0] c_mem,              // packed accumulator bank (16 x 32 bits)
    output logic        done,               // run finished (FSM in DONE)
    // debug observability (on-chip probing via the UART read path)
    output logic [15:0] dbg_a0,              // a_mem[0] tap
    output logic [15:0] dbg_b0,              // b_mem[0] tap
    output logic [31:0] dbg_c0,              // c_reg[0] tap
    output logic [2:0]  dbg_state            // FSM state tap
);
    logic [15:0] a_mem [0:15];   // A operands: 16 x 16-bit, 4 per sparse row
    logic [15:0] b_mem [0:15];   // B operands: 16 x 16-bit, 4 groups of 4
    logic [31:0] c_reg [0:15];   // 4x4 accumulators, one 32-bit register per MAC lane

    // Host-writable operand memories. Reset clears both banks; a host write
    // updates one entry. This port runs at 100 MHz, independent of `ce`.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 16; i++) begin      // clear every A/B entry
                a_mem[i] <= '0;
                b_mem[i] <= '0;
            end
        end else if (host_we) begin                // synchronous host write
            if (!host_sel) a_mem[host_addr] <= host_wdata;   // host_sel = 0 -> A bank
            else           b_mem[host_addr] <= host_wdata;   // host_sel = 1 -> B bank
        end
    end

    logic load;                        // load pulse into all four compressors
    // Stretched accumulator clear: `start` is a 1-cycle pulse at 100 MHz, and
    // its fanout to the 16 accumulators is a long, timing-critical path (the
    // build misses 100 MHz). Holding clear until the next MAC beat gives it
    // many cycles to settle, so the clear can never be missed.
    logic clear_mac;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)     clear_mac <= 1'b0;
        else if (start) clear_mac <= 1'b1;
        else if (ce)    clear_mac <= 1'b0;
    end
    logic [3:0] comp_valid, comp_done;  // per-compressor: output valid / fully drained
    logic signed [15:0] comp_val [0:3]; // current non-zero A value of each row
    logic [1:0]  comp_idx [0:3];        // its index 0..3 inside the row (selects B)

    // MAC datapath clock enable: advances once every 32 cycles (0.2 MHz
    // effective). The float MAC's combinational path (~72 ns, 64 levels) is
    // far too deep for 100 MHz, while all interfaces stay at 100 MHz.
    // Declared before the instances that consume it.
    logic [6:0] div_cnt;    // free-running divider counter
    logic       ce;        // 1-cycle enable, asserted when div_cnt == 31
    logic       start_seen; // sticky start request, consumed on the next ce edge

    // 6.2 MHz -> 0.2 MHz enable generator (ce is high 1 cycle out of 32).
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt <= 7'd0;               // restart the divider
            ce      <= 1'b0;               // no enable out of reset
        end else begin
            div_cnt <= div_cnt + 7'd1;      // 5-bit add: wraps 31 -> 0 naturally
            ce      <= (div_cnt == 7'd1);   // registered compare: one-cycle pulse
        end
    end

    // One compressor per A row. Each compressor holds the four A values of its
    // row, marks the non-zero ones as pending and emits them one per MAC beat
    // (value + index + valid) until it reports done.
    genvar gi;
    generate
        for (gi = 0; gi < 4; gi++) begin : COMP
            compressor4 comp (
                .clk(clk), .rst_n(rst_n), .ce(ce), .load(load),   // MAC-rate clocking
                .v0(a_mem[gi*4 + 0]), .v1(a_mem[gi*4 + 1]),       // the four A values of row gi
                .v2(a_mem[gi*4 + 2]), .v3(a_mem[gi*4 + 3]),
                .out_val(comp_val[gi]),       // non-zero value being emitted
                .out_idx(comp_idx[gi]),       // its column 0..3
                .out_valid(comp_valid[gi]),   // emit strobe for this beat
                .done(comp_done[gi])          // row fully drained
            );
        end
    endgenerate

    // 4x4 MAC array. Row pi receives the compressed A stream of row pi; column
    // pj receives B element pj of every B group, and a_idx selects which one is
    // multiplied. Each lane owns one 32-bit accumulator.
    genvar pi, pj;
    generate
        for (pi = 0; pi < 4; pi++) begin : MAC_ROW
            for (pj = 0; pj < 4; pj++) begin : MAC_COL
                mac #(.USE_FLOAT(USE_FLOAT && (pi < FLOAT_ROWS)),   // float only in the first FLOAT_ROWS rows
                      .USE_INT(INT_EN || (USE_FLOAT && (pi >= FLOAT_ROWS)))) m (   // other rows fall back to int
                    .clk(clk), .rst_n(rst_n), .clear(clear_mac), .ce(ce),   // start clears the accumulator
                    .cfg(cfg),                        // shared datapath configuration
                    .a_val(comp_val[pi]),             // A value from row pi
                    .a_idx(comp_idx[pi]),             // which B element to use
                    .a_valid(comp_valid[pi]),         // accumulate only on valid A beats
                    .b0(b_mem[0*4 + pj]),             // B group 0, column pj
                    .b1(b_mem[1*4 + pj]),             // B group 1, column pj
                    .b2(b_mem[2*4 + pj]),             // B group 2, column pj
                    .b3(b_mem[3*4 + pj]),             // B group 3, column pj
                    .acc(c_reg[pi*4 + pj])            // accumulator for (row pi, column pj)
                );
            end
        end
    endgenerate

    // Flatten the accumulator bank into the 512-bit c_mem output word.
    genvar g;
    generate
        for (g = 0; g < 16; g++) begin : C_PACK
            // on-chip activation (cfg[15]): one piecewise-linear path whose
            // table the host loads - segment = top 2 bits of the value,
            // out = (x >>> shift) + offset. ReLU, GELU, Swish, a custom XyLu...
            // are all just different table contents (like the MAC's formats).
            logic signed [15:0] ax;
            logic [1:0]  aseg;
            logic [3:0]  ash;
            logic signed [15:0] aoff;
            logic signed [16:0] ay;
            assign ax   = $signed(c_reg[g][15:0]);
            assign aseg = c_reg[g][15:14];
            assign ash  = act_param[aseg*32 +: 4];
            assign aoff = act_param[aseg*32 + 16 +: 16];
            assign ay   = (ax >>> ash) + aoff;
            assign c_mem[g*32 +: 32] = cfg[15] ? {{15{ay[15]}}, ay} : c_reg[g];
        end
    endgenerate

    // Control FSM, advanced only on `ce` edges (MAC rate).
    typedef enum logic [2:0] {IDLE, LOAD_C, RUN, LATCH_OUT, DONE} state_t;
    state_t state;
    logic [5:0] run_cnt;         // ce beats spent in RUN (watchdog)

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;          // wait for a start pulse
            load  <= 0;             // compressors not loading
            start_seen <= 0;        // no pending start
            run_cnt <= 0;
        end else begin
            // start is a 1-cycle pulse at the logic clock: latch it until a ce edge
            if (start) start_seen <= 1'b1;
            if (ce) begin                                    // FSM advances every 32nd cycle
                case (state)
                    IDLE:      if (start_seen || start) begin start_seen <= 1'b0; state <= LOAD_C; load <= 1; end  // consume request, arm compressors
                    LOAD_C:    begin load <= 0; run_cnt <= 0; state <= RUN; end       // one beat of load, then compute
                    RUN: begin
                        run_cnt <= run_cnt + 6'd1;
                        // done when every compressor drained; the watchdog
                        // recovers a run that never reports done
                        if (&comp_done || run_cnt > 6'd32) state <= LATCH_OUT;
                    end
                    LATCH_OUT: state <= DONE;                          // let accumulators settle
                    DONE:      state <= IDLE;                          // done stays high for one ce period
                    default:   state <= IDLE;                          // recover from illegal states
                endcase
                // start override (last assignment wins): a new START always
                // restarts the run, whatever state the FSM is in, so a stuck
                // run can never swallow the next job
                if (start_seen) begin
                    start_seen <= 1'b0;
                    state <= LOAD_C;
                    load <= 1;
                end
            end
        end
    end

    assign done = (state == DONE);   // completion flag for the host

    // Debug observability taps (read back through the UART path).
    assign dbg_a0 = a_mem[0];
    assign dbg_b0 = b_mem[0];
    assign dbg_c0 = c_reg[0];
    assign dbg_state = state;
endmodule
