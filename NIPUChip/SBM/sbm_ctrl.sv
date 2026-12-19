// ============================================================================
// sbm_ctrl - SBM command queue and tile table (prototype)
//
// Purpose:
//   The host no longer starts the DMA directly. It writes tile descriptors and
//   enqueues commands; this block pops them one at a time and drives the DMA.
//   Tiles are the unit of scheduling, so one command runs a whole tile.
//
// Host port (one 16-bit word per write, cmd_we):
//   cmd_addr 0..3   tile table entry i: operand base address (low word)
//   cmd_addr 4      command push: cmd_data = {2'b00, tile[1:0], 10'b0} = RUN_TILE
//                              cmd_data = {2'b01, 14'b0}            = CLEAR
//   cmd_addr 5      cfg word (passed through to cfg_out)
//   cmd_addr 6      reserved
//   cmd_addr 7      read: status {busy, fifo_count[2:0], 4'b0}
//
// DMA side: dma_start / dma_src pulse out, dma_done in.
// ============================================================================
module sbm_ctrl (
    input  logic        clk, rst_n,
    input  logic        cmd_we,
    input  logic [3:0]  cmd_addr,
    input  logic [15:0] cmd_data,
    output logic        dma_start,
    output logic [26:0] dma_src,
    input  logic        dma_done,
    output logic        clear_out,
    output logic [15:0] cfg_out,
    output logic        busy,
    output logic [7:0]  status,
    // lane model counters: words moved by the array jobs and the cycles they
    // took, so the host can compute achieved words/s (x 2 bytes = GB/s)
    output logic [15:0] stat_jobs,
    output logic [31:0] stat_cycles,
    output logic [31:0] stat_words,
    // tile cache (near-network operand memory): LRU over 4 slots
    output logic [15:0] cache_hits,
    output logic [15:0] cache_misses
);
    // ---- tile table: 4 entries, 16-bit operand base ----
    logic [15:0] tile_base [0:3];

    // ---- command queue: 4 entries of 16 bits ----
    logic [15:0] fifo [0:3];
    logic [2:0]  count;                 // 0..4
    logic [15:0] head;                  // command being executed

    // ---- runner ----
    typedef enum logic [1:0] {IDLE, RUN, CLEAR_ST} state_t;
    state_t state;

    // tile cache state
    logic [1:0] cache_tag [0:3];
    logic       cache_valid [0:3];
    logic [1:0] cache_lru [0:3];
    logic       hit;
    logic [1:0] hit_slot, victim;

    wire push = cmd_we && (cmd_addr == 4'd4) && (count < 3'd4);
    wire pop  = (state == IDLE) && (count != 0);

    // cache lookup over the command at the head of the queue
    always_comb begin
        hit = 0; hit_slot = 0; victim = 0;
        for (int i = 0; i < 4; i++) begin
            if (cache_valid[i] && cache_tag[i] == fifo[0][3:2]) begin hit = 1; hit_slot = i[1:0]; end
            if (!cache_valid[i] || cache_lru[i] < cache_lru[victim]) victim = i[1:0];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < 4; i++) tile_base[i] <= '0;
            count <= 0; state <= IDLE;
            dma_start <= 0; dma_src <= 0; clear_out <= 0; cfg_out <= 0; busy <= 0;
            stat_jobs <= 0; stat_cycles <= 0; stat_words <= 0;
            cache_hits <= 0; cache_misses <= 0;
            for (int i = 0; i < 4; i++) begin cache_valid[i] <= 0; cache_tag[i] <= 0; cache_lru[i] <= 0; end
        end else begin
            dma_start <= 0; clear_out <= 0;

            if (cmd_we && cmd_addr < 4'd4) tile_base[cmd_addr[1:0]] <= cmd_data;
            if (cmd_we && cmd_addr == 4'd5) cfg_out <= cmd_data;

            // queue push (shift-in at the tail)
            if (push) begin
                fifo[count[1:0]] <= cmd_data;
                count <= count + 3'd1;
            end

            case (state)
                IDLE: begin
                    busy <= 0;
                    if (count != 0) begin
                        head <= fifo[0];
                        for (int i = 0; i < 3; i++) fifo[i] <= fifo[i + 1];
                        count <= count - 3'd1;
                        if (fifo[0][1:0] == 2'b00) begin
                            // RUN_TILE
                            // cache lookup: hit keeps the tile resident,
                            // miss allocates the LRU slot
                            if (hit) begin
                                cache_hits   <= cache_hits + 16'd1;
                                cache_lru[hit_slot] <= cache_lru[hit_slot] + 2'd1;
                            end else begin
                                cache_misses <= cache_misses + 16'd1;
                                cache_valid[victim] <= 1'b1;
                                cache_tag[victim]   <= fifo[0][3:2];
                                cache_lru[victim]   <= 2'd3;
                            end
                            dma_src   <= {11'b0, tile_base[fifo[0][3:2]]};
                            dma_start <= 1;
                            busy      <= 1;
                            stat_jobs  <= stat_jobs + 16'd1;
                            stat_words <= stat_words + 32'd64;   // 32 in + 32 out
                            state     <= RUN;
                        end else begin
                            clear_out <= 1;          // CLEAR
                            busy      <= 1;
                            state     <= CLEAR_ST;
                        end
                    end
                end
                RUN: begin
                    stat_cycles <= stat_cycles + 32'd1;
                    if (dma_done) begin busy <= 0; state <= IDLE; end
                end
                CLEAR_ST: begin busy <= 0; state <= IDLE; end
                default:  state <= IDLE;
            endcase


            if (cmd_we && cmd_addr == 4'd7)
                status <= {busy, count, 4'b0};
        end
    end
endmodule
