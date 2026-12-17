import nipu_pkg::*;
module nipu_top (
    input  logic clk, input  logic uart_rx_in, output logic uart_tx_out,
    output logic [13:0] DDR3_A, output logic [2:0] DDR3_BA,
    output logic DDR3_nCS, DDR3_nRAS, DDR3_nCAS, DDR3_nWE,
    output logic DDR3_CK, DDR3_CKE, DDR3_ODT, DDR3_nRESET,
    output logic [1:0] DDR3_DM, inout wire [15:0] DDR3_DQ, inout wire [1:0] DDR3_DQS
);
    wire clk_100m_pll, clk_400m_pll, clk_400m_90_pll, pll_lock;
    wire clk_100m, clk_400m, clk_400m_90;
    Gowin_rPLL u_pll (.clkout(clk_400m_pll), .clkoutp(clk_400m_90_pll), .lock(pll_lock), .clkoutd(clk_100m_pll), .clkin(clk));
    // Route the PLL clocks through the global clock network, exactly like
    // ddr3_test_top - without BUFGs the DDR3 DQS/IDES8 clocking is unreliable.
    BUFG bufg_400m   (.I(clk_400m_pll),    .O(clk_400m));
    BUFG bufg_400m90 (.I(clk_400m_90_pll), .O(clk_400m_90));
    BUFG bufg_100m   (.I(clk_100m_pll),    .O(clk_100m));

    logic [18:0] rst_cnt = 0; logic sys_rst_n;
    always_ff @(posedge clk_100m or negedge pll_lock) begin
        if (!pll_lock) begin rst_cnt <= 0; sys_rst_n <= 1'b0; end
        else if (rst_cnt < 19'd100_000) begin rst_cnt <= rst_cnt + 1; sys_rst_n <= 1'b0; end
        else sys_rst_n <= 1'b1;
    end

    logic [7:0] rx_data; logic rx_valid;
    uart_rx #(.CLK_FREQ(100_000_000), .BAUD_RATE(115_200)) u_rx (
        .clk(clk_100m), .rst_n(sys_rst_n), .rx_pin(uart_rx_in), .rx_data(rx_data), .rx_valid(rx_valid)
    );

    logic ddr3_rd, ddr3_wr; logic [26:0] ddr3_addr; logic [15:0] ddr3_din, ddr3_dout;
    logic ddr3_data_ready, ddr3_busy, write_level_done, read_calib_done;
    logic [2:0] rclksel_dbg; logic [1:0] rclkpos_dbg;

    // Hybrid memory map: addresses below 32K words live in on-chip BSRAM
    // (fast scratchpad, no calibration); higher addresses go to DDR3 SDRAM
    // (bulk storage).
    wire sel_bram = (ddr3_addr[26:15] == 12'd0);
    wire bram_rd = ddr3_rd && sel_bram;
    wire bram_wr = ddr3_wr && sel_bram;
    logic [15:0] bram_dout; logic bram_ready, bram_busy;
    logic [15:0] sdram_dout; logic sdram_ready, sdram_busy;
    assign ddr3_dout       = sel_bram ? bram_dout  : sdram_dout;
    assign ddr3_data_ready = sel_bram ? bram_ready : sdram_ready;
    assign ddr3_busy       = sel_bram ? bram_busy  : sdram_busy;

    bram_ctrl u_bram (
        .pclk(clk_100m), .fclk(clk_400m), .ck(clk_400m_90), .resetn(sys_rst_n),
        .rd(bram_rd), .wr(bram_wr), .refresh(1'b0), .addr(ddr3_addr),
        .din(ddr3_din), .dout(bram_dout),
        .data_ready(bram_ready), .busy(bram_busy),
        .write_level_done(), .read_calib_done()
    );

    // DDR3 SDRAM for the upper address space. The MAC operand/result storage
    // remains on-chip BSRAM inside `network` (a_mem/b_mem/c_reg).
    ddr3_controller #(.ROW_WIDTH(14), .COL_WIDTH(10)) u_ddr3 (
        .pclk(clk_100m), .fclk(clk_400m), .ck(clk_400m_90), .resetn(sys_rst_n),
        .rd(ddr3_rd && !sel_bram), .wr(ddr3_wr && !sel_bram), .refresh(1'b0), .addr(ddr3_addr),
        .din(ddr3_din), .dout(sdram_dout), .dout128(),
        .data_ready(sdram_ready), .busy(sdram_busy),
        .write_level_done(write_level_done), .wstep(),
        .read_calib_done(read_calib_done),
        .rclkpos(rclkpos_dbg), .rclksel(rclksel_dbg), .debug(),
        .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS),
        .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_nWE(DDR3_nWE), .DDR3_nCS(DDR3_nCS),
        .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_nRESET(DDR3_nRESET),
        .DDR3_DM(DDR3_DM), .DDR3_ODT(DDR3_ODT)
    );

    logic dma_start, dma_done, net_we, net_sel, net_start, net_done;
    logic [3:0] net_addr; logic [15:0] net_wdata; logic [511:0] net_c_mem;
    logic [26:0] dma_src_addr, dma_addr; logic dma_wr, dma_rd; logic [15:0] dma_din;
    // Debug observability: reading address 0x3FFE returns internal probe words
    logic [15:0] dbg_a0, dbg_b0, dbg_rb0; logic [31:0] dbg_c0;

    dma u_dma (
        .clk_100m(clk_100m), .sys_rst_n(sys_rst_n), .start(dma_start), .src_addr(dma_src_addr), .done(dma_done),
        .ddr3_wr(dma_wr), .ddr3_rd(dma_rd), .ddr3_addr(dma_addr), .ddr3_din(dma_din),
        .ddr3_dout(ddr3_dout), .ddr3_data_ready(ddr3_data_ready), .ddr3_busy(ddr3_busy),
        .net_we(net_we), .net_sel(net_sel), .net_addr(net_addr), .net_wdata(net_wdata),
        .net_c_mem(net_c_mem), .net_start(net_start), .net_done(net_done),
        .dbg_rb0(dbg_rb0)
    );

    // Runtime precision config (OP_CONFIG packet). Default: INT12.
    logic [15:0] cfg_reg;
    // Both MAC paths are built; cfg[0] selects int vs float at runtime.
    // Int-only build (IN1-IN16 sweep): USE_FLOAT(0), INT_EN(1)  -> fits GW2A-18C
    // Float build  (FP4-BF16 sweep)   : USE_FLOAT(1), INT_EN(0)
    network #(.USE_FLOAT(1'b1), .INT_EN(1'b1), .FLOAT_ROWS(1)) u_network (
        .clk(clk_100m), .rst_n(sys_rst_n), .cfg(cfg_reg),
        .host_we(net_we), .host_sel(net_sel), .host_addr(net_addr), .host_wdata(net_wdata),
        .start(net_start), .c_mem(net_c_mem), .done(net_done),
        .dbg_a0(dbg_a0), .dbg_b0(dbg_b0), .dbg_c0(dbg_c0)
    );

    // UART Packet Parser
    typedef enum logic [2:0] {IDLE, ADDR0, ADDR1, ADDR2, ADDR3, DATA0, DATA1, EXEC} state_t;
    state_t state;
    logic [31:0] pkt_addr; logic [15:0] pkt_data;
    wire  [26:0] clean_addr = {pkt_addr[26:18], 2'b00, pkt_addr[15:0]};
    logic read_req_flag; logic [26:0] read_addr;
    logic uart_wr; logic [26:0] uart_addr; logic [15:0] uart_din;

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin 
            state <= IDLE; dma_start <= 0; uart_wr <= 0; read_req_flag <= 0;
            cfg_reg <= 16'h0018;   // INT12 default
        end else begin
            dma_start <= 0; uart_wr <= 0; read_req_flag <= 0;
            case (state)
                IDLE: if (rx_valid && rx_data == 8'hAA) state <= ADDR0;
                ADDR0: if (rx_valid) begin pkt_addr[31:24] <= rx_data; state <= ADDR1; end
                ADDR1: if (rx_valid) begin pkt_addr[23:16] <= rx_data; state <= ADDR2; end
                ADDR2: if (rx_valid) begin pkt_addr[15:8]  <= rx_data; state <= ADDR3; end
                ADDR3: if (rx_valid) begin pkt_addr[7:0]   <= rx_data; state <= DATA0; end
                DATA0: if (rx_valid) begin pkt_data[15:8]  <= rx_data; state <= DATA1; end
                DATA1: if (rx_valid) begin pkt_data[7:0]   <= rx_data; state <= EXEC; end
                EXEC: begin
                    case (pkt_addr[17:16])
                        OP_WRITE: begin
                            // Only issue once DDR3 calibration is done; during init the
                            // controller ignores rd/wr and busy stays low, so early
                            // commands would be silently dropped.
                            if (!ddr3_busy && (read_calib_done || clean_addr[26:15] == 0)) begin uart_addr <= clean_addr; uart_din <= pkt_data; uart_wr <= 1; state <= IDLE; end
                        end
                        OP_START: begin
                            if (read_calib_done || (clean_addr[26:15] == 0 && clean_addr[14:0] < 15'd32737)) begin dma_src_addr <= clean_addr; dma_start <= 1; state <= IDLE; end
                        end
                        OP_CONFIG: begin cfg_reg <= pkt_data; state <= IDLE; end
                        OP_READ: begin read_addr <= clean_addr; read_req_flag <= 1; state <= IDLE; end
                    endcase
                end
            endcase
        end
    end

    // Status letter sent every ~50ms while the read engine is idle:
    // L=no PLL lock, R=in reset, W=write leveling, C+x=read calib, K=ready
    logic [7:0] status_char;
    always_comb begin
        if (!pll_lock)               status_char = 8'h4C; // 'L'
        else if (!sys_rst_n)         status_char = 8'h52; // 'R'
        else if (!write_level_done)  status_char = 8'h57; // 'W'
        else if (!read_calib_done)   status_char = 8'h43 + {5'b0, rclksel_dbg}; // 'C'+
        else                         status_char = 8'h4B; // 'K'
    end

    // Read Engine
    typedef enum logic [2:0] {R_IDLE, R_WAIT_IDLE, R_WAIT_BUSY, R_WAIT_DATA, R_CAPTURE, R_TX_SETUP, R_TX_WAIT, R_TX_NEXT} rstate_t;
    rstate_t rstate;
    logic [5:0] r_idx;
    logic [5:0] cap_cnt;
    logic [15:0] r_buffer [0:31];
    logic [3:0] tx_nibble_idx;
    logic uart_tx_start; logic [7:0] uart_tx_data; logic uart_tx_busy;
    logic rd_pulse;
    logic [22:0] st_timer;
    logic status_en;

    wire uart_read_active = (rstate != R_IDLE);
    assign ddr3_wr = uart_read_active ? 1'b0 : (uart_wr | dma_wr);
    assign ddr3_rd = uart_read_active ? rd_pulse : dma_rd;
    assign ddr3_addr = uart_read_active ? (read_addr + r_idx) : (uart_wr ? uart_addr : dma_addr);
    assign ddr3_din = uart_wr ? uart_din : dma_din;

    // Debug probe: reading address 0x3FFE streams internal signals instead of memory
    wire dbg_read = (read_addr == 27'h0003FFE);
    logic [15:0] dbg_word;
    always_comb begin
        case (r_idx)
            6'd0:    dbg_word = dbg_a0;
            6'd1:    dbg_word = dbg_b0;
            6'd2:    dbg_word = dbg_c0[15:0];
            6'd3:    dbg_word = dbg_c0[31:16];
            6'd4:    dbg_word = dbg_rb0;
            6'd5:    dbg_word = cfg_reg;
            default: dbg_word = 16'hDEAD;
        endcase
    end
    wire [15:0] tx_word = dbg_read ? dbg_word : r_buffer[r_idx];

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rstate <= R_IDLE; r_idx <= 0; tx_nibble_idx <= 0; rd_pulse <= 0; uart_tx_start <= 0;
            status_en <= 0; st_timer <= 0;
        end else begin            uart_tx_start <= 0; rd_pulse <= 0;
            case (rstate)
                R_IDLE: begin
                    if (read_req_flag && (read_calib_done || (read_addr[26:15] == 0 && read_addr[14:0] < 15'd32737))) begin r_idx <= 0; status_en <= 0; rstate <= R_WAIT_IDLE; end
                    else if (status_en) begin
                        st_timer <= st_timer + 1;
                        if (st_timer == 23'd5_000_000) begin
                            st_timer <= 0;
                            if (!uart_tx_busy) begin uart_tx_start <= 1; uart_tx_data <= status_char; end
                        end
                    end
                end
                R_WAIT_IDLE: if (!ddr3_busy) begin rd_pulse <= 1; rstate <= R_WAIT_BUSY; end
                R_WAIT_BUSY: if (ddr3_busy) rstate <= R_WAIT_DATA;
                R_WAIT_DATA: if (ddr3_data_ready) begin
                    // data_ready marks the command pipeline slot, not valid read
                    // data: the DDR3 burst (CL + SERDES) lands ~14 cycles later
                    // and the IDES8 deserializers keep shifting during it.
                    // Wait for the burst to finish before capturing dout.
                    cap_cnt <= 0; rstate <= R_CAPTURE;
                end
                R_CAPTURE: begin
                    cap_cnt <= cap_cnt + 1;
                    if (cap_cnt == 6'd30) begin
                        r_buffer[r_idx] <= ddr3_dout;
                        if (r_idx == 31) begin r_idx <= 0; tx_nibble_idx <= 0; rstate <= R_TX_SETUP; end
                        else begin r_idx <= r_idx + 1; rstate <= R_WAIT_IDLE; end
                    end
                end
                R_TX_SETUP: begin
                    if (!uart_tx_busy) begin
                        uart_tx_start <= 1;
                        if (tx_nibble_idx < 4) uart_tx_data <= hex2ascii(tx_word[(3-tx_nibble_idx)*4 +: 4]);
                        else if (tx_nibble_idx == 4) uart_tx_data <= 8'h0D;
                        else uart_tx_data <= 8'h0A;
                        rstate <= R_TX_WAIT;
                    end
                end
                R_TX_WAIT: begin
                    uart_tx_start <= 0;
                    if (uart_tx_busy) rstate <= R_TX_NEXT;
                end
                R_TX_NEXT: begin
                    if (!uart_tx_busy) begin
                        if (tx_nibble_idx == 5) begin
                            tx_nibble_idx <= 0;
                            if (r_idx == 31) rstate <= R_IDLE;
                            else begin r_idx <= r_idx + 1; rstate <= R_TX_SETUP; end
                        end else begin
                            tx_nibble_idx <= tx_nibble_idx + 1;
                            rstate <= R_TX_SETUP;
                        end
                    end
                end
            endcase
        end
    end

    uart_tx #(.CLK_FREQ(100_000_000), .BAUD_RATE(115_200)) u_tx (
        .clk(clk_100m), .rst_n(sys_rst_n),
        .tx_start(uart_tx_start), .tx_data(uart_tx_data),
        .tx_pin(uart_tx_out), .tx_busy(uart_tx_busy)
    );
endmodule
