module dma (
    input  logic clk_100m, input  logic sys_rst_n,
    input  logic start, input  logic [26:0] src_addr, output logic done,
    
    // DDR3 Interface
    output logic        ddr3_wr, output logic        ddr3_rd,
    output logic [26:0] ddr3_addr, output logic [15:0] ddr3_din,
    input  logic [15:0] ddr3_dout, input  logic        ddr3_data_ready, input  logic        ddr3_busy,
    
    // Network Interface
    output logic        net_we, output logic        net_sel,
    output logic [3:0]  net_addr, output logic [15:0] net_wdata,
    input  logic [511:0] net_c_mem, output logic        net_start, input  logic        net_done,
    output logic [15:0] dbg_rb0
);
    typedef enum logic [3:0] {
        IDLE, READ_REQ, READ_WAIT, READ_CAPTURE, LOAD_NET, MAC_START, MAC_WAIT, WRITE_REQ, DONE
    } state_t;
    state_t state;
    
    logic [5:0] idx;
    logic [5:0] cap_cnt;
    logic [15:0] read_buffer [0:31];

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            state <= IDLE; ddr3_rd <= 0; ddr3_wr <= 0; net_we <= 0; net_sel <= 0; net_start <= 0; idx <= 0; done <= 0;
            ddr3_addr <= 0; ddr3_din <= 0; cap_cnt <= 0;
        end else begin
            ddr3_rd <= 0; ddr3_wr <= 0; net_we <= 0; net_start <= 0;
            ddr3_din <= 16'd0; 

            case (state)
                IDLE: begin
                    done <= 0;
                    if (start) begin idx <= 0; state <= READ_REQ; end
                end
                
                // 1. Read Matrices A and B (32 words)
                READ_REQ: begin
                    if (!ddr3_busy) begin
                        ddr3_addr <= src_addr + idx; ddr3_rd <= 1; state <= READ_WAIT;
                    end
                end
                
                READ_WAIT: begin
                    if (ddr3_data_ready) begin
                        // data_ready marks the command slot, not valid data: the
                        // DDR3 burst lands ~14 cycles later. Wait it out first.
                        cap_cnt <= 0;
                        state <= READ_CAPTURE;
                    end
                end

                READ_CAPTURE: begin
                    cap_cnt <= cap_cnt + 1;
                    if (cap_cnt == 6'd30) begin
                        read_buffer[idx] <= ddr3_dout;
                        if (idx == 31) begin idx <= 0; state <= LOAD_NET; end
                        else begin idx <= idx + 1; state <= READ_REQ; end
                    end
                end
                
                // 2. Load into MACs
                LOAD_NET: begin
                    if (idx < 32) begin
                        net_we <= 1;
                        net_sel <= (idx < 16) ? 1'b0 : 1'b1; // 0 for A, 1 for B
                        net_addr <= (idx < 16) ? idx[3:0] : (idx - 6'd16);
                        net_wdata <= read_buffer[idx];
                        idx <= idx + 1;
                    end else begin
                        net_we <= 0; idx <= 0; state <= MAC_START;
                    end
                end
                
                // 3. Start Computation
                MAC_START: begin net_start <= 1; state <= MAC_WAIT; end
                MAC_WAIT: if (net_done) begin idx <= 0; state <= WRITE_REQ; end
                
                // 4. Write result C back to DDR3 (512 bits = 32 words of 16 bits)
                WRITE_REQ: begin
                    if (!ddr3_busy) begin
                        // Address mapping: C is written starting at src_addr + 32
                        ddr3_addr <= src_addr + 32 + idx;
                        // Extract 16-bit chunks from the 512-bit net_c_mem
                        ddr3_din <= net_c_mem[idx * 16 +: 16];
                        ddr3_wr <= 1;
                        state <= WRITE_REQ; // Stay here to keep writing
                        
                        if (idx == 31) begin
                            state <= DONE;
                        end else begin
                            idx <= idx + 1;
                        end
                    end
                end
                
                DONE: begin done <= 1; state <= IDLE; end
                default: state <= IDLE;
            endcase
        end
    end

    assign dbg_rb0 = read_buffer[0];
endmodule
