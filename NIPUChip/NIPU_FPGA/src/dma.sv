// ============================================================================
// dma - DDR3 <-> NIPU network data mover for one matrix-multiply job.
//
// Purpose:
//   Reads two 16x16 operand matrices (A and B, 32 x 16-bit words total) from
//   DDR3, pushes them into the MAC operand memories inside the network,
//   starts the MAC array, and writes the 512-bit result C (32 x 16-bit words)
//   back to DDR3. It bridges bulk DDR3 storage and the on-chip MAC memories.
//
// Key inputs:
//   clk_100m        - controller-side clock (DDR3 command/UI clock).
//   sys_rst_n       - active-low reset.
//   start           - pulse to launch one job.
//   src_addr        - DDR3 word address of matrix A; B follows at +16 and the
//                     result C is written at +32.
//   ddr3_dout       - read data from DDR3.
//   ddr3_data_ready - command-slot ready (NOT valid data; see READ_WAIT).
//   ddr3_busy       - controller busy; gates new commands.
//   net_c_mem       - 512-bit MAC result from the network.
//   net_done        - MAC array finished.
//
// Key outputs:
//   ddr3_wr/rd, ddr3_addr, ddr3_din - DDR3 command/data interface.
//   net_we/net_sel/net_addr/net_wdata - operand write port into the MACs
//       (net_sel=0 -> A, net_sel=1 -> B).
//   net_start       - start the MAC array.
//   done            - one-cycle completion pulse.
//   dbg_rb0         - first captured read word (debug probe).
//
// Algorithm / flow (FSM):
//   IDLE         : wait for start.
//   READ_REQ     : issue a DDR3 read for src_addr+idx (idx = 0..31).
//   READ_WAIT    : wait for data_ready, then time out the DDR3 burst latency.
//   READ_CAPTURE : count ~30 cycles for the burst, capture dout into
//                  read_buffer[idx], then next word or LOAD_NET.
//   LOAD_NET     : write the 32 buffered words into the MAC operand memories
//                  (first 16 -> A, last 16 -> B), then MAC_START.
//   MAC_START    : pulse net_start.
//   MAC_WAIT     : wait for net_done.
//   WRITE_REQ    : stream C back to DDR3 at src_addr+32+idx, 16 bits at a
//                  time from the 512-bit net_c_mem, until idx == 31.
//   DONE         : pulse done, return to IDLE.
// ============================================================================
module dma (
    input  logic clk_100m, input  logic sys_rst_n,     // clock / active-low reset
    input  logic start, input  logic [26:0] src_addr, output logic done, // job launch / base address / completion
    
    // DDR3 Interface
    output logic        ddr3_wr, output logic        ddr3_rd,   // write / read command strobes
    output logic [26:0] ddr3_addr, output logic [15:0] ddr3_din, // command address / write data
    input  logic [15:0] ddr3_dout, input  logic        ddr3_data_ready, input  logic        ddr3_busy, // read data / slot ready / controller busy
    
    // Network Interface
    output logic        net_we, output logic        net_sel,   // operand write enable / A(0) or B(1) select
    output logic [3:0]  net_addr, output logic [15:0] net_wdata, // operand address / operand word
    input  logic [511:0] net_c_mem, output logic        net_start, input  logic        net_done, // result / start / finished
    output logic [15:0] dbg_rb0,                                 // debug: first read word
    output logic [3:0]  dbg_state,                               // debug: FSM state
    output logic [5:0]  dbg_idx,                                 // debug: current word index
    output logic        dbg_cap,                                // debug: read word being captured
    output logic        dbg_mis,                                // debug: two reads of one word differ
    output logic        job_abort                               // 1-cycle pulse: the job was abandoned
);
    typedef enum logic [3:0] {
        IDLE, READ_REQ, READ_WAIT, READ_CAPTURE, LOAD_NET, MAC_START, MAC_WAIT, WRITE_REQ, DONE
    } state_t;                                     // one-job control FSM
    state_t state;
    
    logic [5:0] idx;                               // 0..31 word index (read, load and write phases)
    logic [5:0] cap_cnt;                           // burst-latency counter in READ_CAPTURE
    logic [9:0] rd_wdog;                           // READ_WAIT timeout: reissue a lost read
    logic [23:0] no_progress;                      // cycles since the last real progress
    logic second;                                 // 1: re-reading the same word to verify it
    logic [15:0] dout_first;                       // first read of the word being verified
    logic [3:0] retry;                            // verification retries for this word
    logic [15:0] read_buffer [0:31];               // 32-word staging buffer for A and B
    // progress markers: a captured read word or an operand/result write
    wire progress_ev = (state == READ_CAPTURE && cap_cnt == 6'd30) ||
                       (state == LOAD_NET && net_we) || (state == WRITE_REQ && ddr3_wr);

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin                      // reset: idle and deassert all commands
            state <= IDLE; ddr3_rd <= 0; ddr3_wr <= 0; net_we <= 0; net_sel <= 0; net_start <= 0; idx <= 0; done <= 0;
            ddr3_addr <= 0; ddr3_din <= 0; cap_cnt <= 0; no_progress <= 0; job_abort <= 0;
            second <= 0; dout_first <= 0; retry <= 0;
        end else begin
            ddr3_rd <= 0; ddr3_wr <= 0; net_we <= 0; net_start <= 0; // default: commands are 1-cycle pulses
            ddr3_din <= 16'd0; 
            job_abort <= 0;
            // progress watchdog: a job with no captured/written word for ~32 ms
            // (longer than any host read block) is stuck - drop it and reset the
            // network so it cannot leak into the next job
            if (state == IDLE || progress_ev) no_progress <= 0;
            else no_progress <= no_progress + 24'd1;

            case (state)
                IDLE: begin
                    done <= 0;                    // clear the completion pulse
                    if (start) begin idx <= 0; state <= READ_REQ; end // launch a new job
                end
                
                // 1. Read Matrices A and B (32 words)
                READ_REQ: begin
                    rd_wdog <= 0;
                    if (!ddr3_busy) begin          // only issue when the controller is free
                        ddr3_addr <= src_addr + idx; ddr3_rd <= 1; state <= READ_WAIT; // A at +0..15, B at +16..31
                    end
                end
                
                READ_WAIT: begin
                    rd_wdog <= rd_wdog + 1;
                    if (ddr3_data_ready) begin
                        // data_ready marks the command slot, not valid data: the
                        // DDR3 burst lands ~14 cycles later. Wait it out first.
                        cap_cnt <= 0;
                        state <= READ_CAPTURE;
                    end else if (rd_wdog > 10'd500) begin
                        // the read command was masked (e.g. the UART read engine
                        // owned the memory port) and no data will ever arrive:
                        // reissue it instead of hanging forever
                        state <= READ_REQ;
                    end
                end

                READ_CAPTURE: begin
                    cap_cnt <= cap_cnt + 1;
                    if (cap_cnt == 6'd30) begin     // burst + SERDES latency elapsed: dout is valid
                        if (!second) begin
                            // keep the first read and read the same word again
                            dout_first <= ddr3_dout;
                            second <= 1'b1;
                            state <= READ_REQ;
                        end else if (ddr3_dout == dout_first || retry == 4'd8) begin
                            // two reads agree (or we give up): the word is good
                            second <= 1'b0;
                            retry <= 0;
                            read_buffer[idx] <= ddr3_dout;
                            if (idx == 31) begin idx <= 0; state <= LOAD_NET; end // all 32 words read
                            else begin idx <= idx + 1; state <= READ_REQ; end   // fetch the next word
                        end else begin
                            // the two reads differ: the word was captured from a
                            // foreign transaction, read it again
                            retry <= retry + 1;
                            second <= 1'b0;
                            state <= READ_REQ;
                        end
                    end
                end
                
                // 2. Load into MACs
                LOAD_NET: begin
                    if (idx < 32) begin
                        net_we <= 1;                // write one operand word per cycle
                        net_sel <= (idx < 16) ? 1'b0 : 1'b1; // 0 for A, 1 for B
                        net_addr <= (idx < 16) ? idx[3:0] : (idx - 6'd16); // A/B row index 0..15
                        net_wdata <= read_buffer[idx]; // word captured from DDR3
                        idx <= idx + 1;
                    end else begin
                        net_we <= 0; idx <= 0; state <= MAC_START; // both operands loaded
                    end
                end
                
                // 3. Start Computation
                MAC_START: begin net_start <= 1; state <= MAC_WAIT; end // pulse the MAC array
                MAC_WAIT: if (net_done) begin idx <= 0; state <= WRITE_REQ; end // wait for C
                
                // 4. Write result C back to DDR3 (512 bits = 32 words of 16 bits)
                WRITE_REQ: begin
                    if (!ddr3_busy) begin          // one write per free controller cycle
                        // Address mapping: C is written starting at src_addr + 32
                        ddr3_addr <= src_addr + 32 + idx;
                        // Extract 16-bit chunks from the 512-bit net_c_mem
                        ddr3_din <= net_c_mem[idx * 16 +: 16];
                        ddr3_wr <= 1;
                        state <= WRITE_REQ; // Stay here to keep writing
                        
                        if (idx == 31) begin
                            state <= DONE;        // last word written (overrides WRITE_REQ)
                        end else begin
                            idx <= idx + 1;       // advance to the next 16-bit chunk
                        end
                    end
                end
                
                DONE: begin done <= 1; state <= IDLE; end // pulse done and re-arm
                default: state <= IDLE;
            endcase
            // stall override (last assignment wins): a stuck job never blocks
            // the next START
            if (no_progress > 24'd400_000 && state != IDLE) begin
                no_progress <= 0;
                state <= IDLE;
                job_abort <= 1;
            end
        end
    end

    assign dbg_rb0 = read_buffer[0];               // expose the first operand word for debug
    assign dbg_state = state;                      // expose the FSM state for debug
    assign dbg_idx = idx;
    assign dbg_cap = (state == READ_CAPTURE && cap_cnt == 6'd30);
    assign dbg_mis = (state == READ_CAPTURE && cap_cnt == 6'd30 && second && (ddr3_dout != dout_first));
endmodule
