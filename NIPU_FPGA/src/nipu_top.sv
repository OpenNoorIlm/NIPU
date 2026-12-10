import nipu_pkg::*;
module nipu_top (
    input  logic clk, input  logic uart_rx_in, output logic uart_tx_out,
    output logic [13:0] DDR3_A, output logic [2:0] DDR3_BA,
    output logic DDR3_nCS, DDR3_nRAS, DDR3_nCAS, DDR3_nWE,
    output logic DDR3_CK, DDR3_CKE, DDR3_ODT, DDR3_nRESET,
    output logic [1:0] DDR3_DM, inout wire [15:0] DDR3_DQ, inout wire [1:0] DDR3_DQS
);
    wire clk_100m, clk_400m, clk_400m_90, pll_lock;
    Gowin_rPLL u_pll (.clkout(clk_400m), .clkoutp(clk_400m_90), .lock(pll_lock), .clkoutd(clk_100m), .clkin(clk));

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

    // DDR3 MAIN MEMORY
    ddr3_controller #(.ROW_WIDTH(14), .COL_WIDTH(10)) u_ddr3 (
        .pclk(clk_100m), .fclk(clk_400m), .ck(clk_400m_90), .resetn(sys_rst_n),
        .rd(ddr3_rd), .wr(ddr3_wr), .refresh(1'b0), .addr(ddr3_addr), .din(ddr3_din), .dout(ddr3_dout),
        .dout128(), .data_ready(ddr3_data_ready), .busy(ddr3_busy),
        .write_level_done(write_level_done), .wstep(), .read_calib_done(read_calib_done),
        .rclkpos(), .rclksel(), .debug(),
        .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_nWE(DDR3_nWE), .DDR3_nCS(DDR3_nCS),
        .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_nRESET(DDR3_nRESET), .DDR3_DM(DDR3_DM), .DDR3_ODT(DDR3_ODT)
    );

    logic dma_start, dma_done, net_we, net_sel, net_start, net_done;
    logic [3:0] net_addr; logic [15:0] net_wdata; logic [511:0] net_c_mem;
    logic [26:0] dma_src_addr, dma_addr; logic dma_wr, dma_rd; logic [15:0] dma_din;

    // DMA moves DDR3 -> BRAM Cache
    dma u_dma (
        .clk_100m(clk_100m), .sys_rst_n(sys_rst_n), .start(dma_start), .src_addr(dma_src_addr), .done(dma_done),
        .ddr3_wr(dma_wr), .ddr3_rd(dma_rd), .ddr3_addr(dma_addr), .ddr3_din(dma_din),
        .ddr3_dout(ddr3_dout), .ddr3_data_ready(ddr3_data_ready), .ddr3_busy(ddr3_busy),
        .net_we(net_we), .net_sel(net_sel), .net_addr(net_addr), .net_wdata(net_wdata),
        .net_c_mem(net_c_mem), .net_start(net_start), .net_done(net_done)
    );

    // 16 MAC Array (Internally uses BRAM for a_mem/b_mem cache)
    network #(.USE_FLOAT(1'b0)) u_network (
        .clk(clk_100m), .rst_n(sys_rst_n), .cfg(16'h0018),
        .host_we(net_we), .host_sel(net_sel), .host_addr(net_addr), .host_wdata(net_wdata),
        .start(net_start), .c_mem(net_c_mem), .done(net_done)
    );

    typedef enum logic [2:0] {IDLE, ADDR0, ADDR1, ADDR2, ADDR3, DATA0, DATA1, EXEC} state_t;
    state_t state;
    logic [31:0] pkt_addr; logic [15:0] pkt_data;
    wire  [26:0] clean_addr = {pkt_addr[26:18], 2'b00, pkt_addr[15:0]};
    logic read_req_flag; logic [26:0] read_addr;
    logic uart_wr; logic [26:0] uart_addr; logic [15:0] uart_din;
    logic write_pending;

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) write_pending <= 1'b0;
        else if (uart_wr) write_pending <= 1'b1;
        else if (write_pending && !ddr3_busy) write_pending <= 1'b0;
    end

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin 
            state <= IDLE; dma_start <= 0; uart_wr <= 0; read_req_flag <= 0;
        end else begin
            dma_start <= 0; uart_wr <= 0; read_req_flag <= 0;
            case (state)
                IDLE: if (rx_valid && rx_data == 8'hAA && read_calib_done) state <= ADDR0;
                ADDR0: if (rx_valid) begin pkt_addr[31:24] <= rx_data; state <= ADDR1; end
                ADDR1: if (rx_valid) begin pkt_addr[23:16] <= rx_data; state <= ADDR2; end
                ADDR2: if (rx_valid) begin pkt_addr[15:8]  <= rx_data; state <= ADDR3; end
                ADDR3: if (rx_valid) begin pkt_addr[7:0]   <= rx_data; state <= DATA0; end
                DATA0: if (rx_valid) begin pkt_data[15:8]  <= rx_data; state <= DATA1; end
                DATA1: if (rx_valid) begin pkt_data[7:0]   <= rx_data; state <= EXEC; end
                EXEC: begin
                    case (pkt_addr[17:16])
                        OP_WRITE: begin
                            if (!ddr3_busy) begin uart_addr <= clean_addr; uart_din <= pkt_data; uart_wr <= 1; state <= IDLE; end
                        end
                        OP_START: begin dma_src_addr <= clean_addr; dma_start <= 1; state <= IDLE; end
                        OP_CONFIG: state <= IDLE;
                        OP_READ: begin read_addr <= clean_addr; read_req_flag <= 1; state <= IDLE; end
                    endcase
                end
            endcase
        end
    end

    typedef enum logic [2:0] {R_IDLE, R_WAIT_IDLE, R_WAIT_BUSY, R_WAIT_DATA, R_TX_SETUP, R_TX_WAIT, R_TX_NEXT, R_TIMEOUT} rstate_t;
    rstate_t rstate;
    logic [5:0] r_idx; logic [7:0] rd_timeout;
    logic [15:0] r_buffer [0:31];
    logic [3:0] tx_nibble_idx;
    logic uart_tx_start; logic [7:0] uart_tx_data; logic uart_tx_busy;
    logic rd_pulse;

    wire uart_read_active = (rstate != R_IDLE);
    assign ddr3_wr = uart_read_active ? 1'b0 : (uart_wr | dma_wr);
    assign ddr3_rd = uart_read_active ? rd_pulse : dma_rd;
    assign ddr3_addr = uart_read_active ? (read_addr + r_idx) : ((uart_wr | write_pending) ? uart_addr : dma_addr);
    assign ddr3_din = (uart_wr | write_pending) ? uart_din : dma_din;

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rstate <= R_IDLE; r_idx <= 0; rd_timeout <= 0; tx_nibble_idx <= 0;
            rd_pulse <= 0; uart_tx_start <= 0;
        end else begin
            uart_tx_start <= 0; rd_pulse <= 0;
            case (rstate)
                R_IDLE: begin
                    rd_timeout <= 0;
                    if (read_req_flag) begin r_idx <= 0; rstate <= R_WAIT_IDLE; end
                end
                R_WAIT_IDLE: begin
                    if (!ddr3_busy) begin rd_pulse <= 1; rd_timeout <= 0; rstate <= R_WAIT_BUSY; end
                    else if (rd_timeout >= 8'd100) begin rd_timeout <= 0; rstate <= R_TIMEOUT; end
                    else rd_timeout <= rd_timeout + 1;
                end
                R_WAIT_BUSY: begin
                    if (ddr3_busy) begin rd_timeout <= 0; rstate <= R_WAIT_DATA; end
                    else if (rd_timeout >= 8'd100) begin rd_timeout <= 0; rstate <= R_TIMEOUT; end
                    else rd_timeout <= rd_timeout + 1;
                end
                R_WAIT_DATA: begin
                    if (ddr3_data_ready) begin
                        rd_timeout <= 0;
                        r_buffer[r_idx] <= ddr3_dout;
                        if (r_idx == 31) begin r_idx <= 0; tx_nibble_idx <= 0; rstate <= R_TX_SETUP; end
                        else begin r_idx <= r_idx + 1; rstate <= R_WAIT_IDLE; end
                    end else if (rd_timeout >= 8'd100) begin
                        rd_timeout <= 0;
                        r_buffer[r_idx] <= 16'hDEAD;
                        if (r_idx == 31) begin r_idx <= 0; tx_nibble_idx <= 0; rstate <= R_TX_SETUP; end
                        else begin r_idx <= r_idx + 1; rstate <= R_WAIT_IDLE; end
                    end else rd_timeout <= rd_timeout + 1;
                end
                R_TIMEOUT: begin
                    r_buffer[r_idx] <= 16'hFFFF;
                    if (r_idx == 31) begin r_idx <= 0; tx_nibble_idx <= 0; rstate <= R_TX_SETUP; end
                    else begin r_idx <= r_idx + 1; rstate <= R_WAIT_IDLE; end
                end
                R_TX_SETUP: begin
                    uart_tx_start <= 1;
                    if (tx_nibble_idx < 4)
                        uart_tx_data <= hex2ascii(r_buffer[r_idx][(3-tx_nibble_idx)*4 +: 4]);
                    else if (tx_nibble_idx == 4) uart_tx_data <= 8'h0D;
                    else uart_tx_data <= 8'h0A;
                    rstate <= R_TX_WAIT;
                end
                R_TX_WAIT: begin
                    uart_tx_start <= 0;
                    if (uart_tx_busy) begin rd_timeout <= 0; rstate <= R_TX_NEXT; end
                    else if (rd_timeout >= 8'd100) begin rd_timeout <= 0; rstate <= R_TX_NEXT; end
                    else rd_timeout <= rd_timeout + 1;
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
