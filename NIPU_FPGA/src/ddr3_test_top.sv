module ddr3_test_top (
    input  logic clk,       
    output logic uart_tx_out,
    output logic [13:0] DDR3_A, output logic [2:0] DDR3_BA,
    output logic DDR3_nCS, output logic DDR3_nRAS, output logic DDR3_nCAS, output logic DDR3_nWE,
    output logic DDR3_CK, output logic DDR3_CKE, output logic DDR3_ODT, output logic DDR3_nRESET,
    output logic [1:0] DDR3_DM,
    inout  wire  [15:0] DDR3_DQ, inout  wire  [1:0] DDR3_DQS
);
    wire clk_100m, clk_400m, clk_400m_90, pll_lock;
    wire clk_400m_buf, clk_400m_90_buf, clk_100m_buf;
    Gowin_rPLL u_pll (.clkout(clk_400m), .clkoutp(clk_400m_90), .lock(pll_lock), .clkoutd(clk_100m), .clkin(clk));

    // BUFG-isolate each PLL clock so they get separate global clock buffers.
    BUFG bufg_400m  (.I(clk_400m),  .O(clk_400m_buf));
    BUFG bufg_400m90(.I(clk_400m_90), .O(clk_400m_90_buf));
    BUFG bufg_100m  (.I(clk_100m),  .O(clk_100m_buf));

    logic [18:0] rst_cnt = 0; logic sys_rst_n;
    always_ff @(posedge clk or negedge pll_lock) begin
        if (!pll_lock) begin rst_cnt <= 0; sys_rst_n <= 1'b0; end
        else if (rst_cnt < 19'd500_000) begin rst_cnt <= rst_cnt + 1; sys_rst_n <= 1'b0; end
        else sys_rst_n <= 1'b1;
    end

    logic rd, wr, refresh, data_ready, busy, write_level_done, read_calib_done;
    logic [26:0] addr; logic [15:0] din, dout;

    typedef enum logic [2:0] {IDLE, WRITE_CMD, WAIT_WRITE, READ_CMD, WAIT_READ, PASS, FAIL} state_t;
    state_t state; logic [7:0] delay_cnt;

    // DEBUG WIRES
    logic [2:0] dbg_rclksel;
    logic [1:0] dbg_rclkpos;

    ddr3_controller #(.ROW_WIDTH(14), .COL_WIDTH(10)) u_ddr3 (
        .pclk(clk_100m_buf), .fclk(clk_400m_buf), .ck(clk_400m_90_buf), .resetn(sys_rst_n),
        .rd(rd), .wr(wr), .refresh(1'b0), .addr(addr), .din(din), .dout(dout),
        .dout128(), .data_ready(data_ready), .busy(busy),
        .write_level_done(write_level_done), .wstep(), .read_calib_done(read_calib_done),
        .rclkpos(dbg_rclkpos), .rclksel(dbg_rclksel), .debug(),
        .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_nWE(DDR3_nWE), .DDR3_nCS(DDR3_nCS),
        .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_nRESET(DDR3_nRESET), .DDR3_DM(DDR3_DM), .DDR3_ODT(DDR3_ODT)
    );

    always_ff @(posedge clk_100m_buf or negedge sys_rst_n) begin
        if (!sys_rst_n) begin state <= IDLE; rd <= 0; wr <= 0; addr <= 0; delay_cnt <= 0; end 
        else begin
            case (state)
                IDLE: if (read_calib_done) state <= WRITE_CMD;
                WRITE_CMD: begin addr <= 27'd0; din <= 16'h1234; wr <= 1; state <= WAIT_WRITE; delay_cnt <= 0; end
                WAIT_WRITE: begin wr <= 0; if (delay_cnt == 8'd100) state <= READ_CMD; else delay_cnt <= delay_cnt + 1; end
                READ_CMD: begin addr <= 27'd0; rd <= 1; state <= WAIT_READ; delay_cnt <= 0; end
                WAIT_READ: begin
                    rd <= 0;
                    if (data_ready) begin if (dout == 16'h1234) state <= PASS; else state <= FAIL; end 
                    else if (delay_cnt == 8'd100) state <= FAIL;
                    else delay_cnt <= delay_cnt + 1;
                end
                PASS, FAIL: state <= state;
            endcase
        end
    end

    logic uart_tx_start, uart_tx_busy;
    logic [7:0] uart_tx_data;
    logic [24:0] timer;
    always_ff @(posedge clk or negedge pll_lock) begin
        if (!pll_lock) begin timer <= 0; uart_tx_start <= 0; end 
        else if (timer == 1_350_000) begin timer <= 0; uart_tx_start <= 1'b1; end 
        else begin timer <= timer + 1; if (uart_tx_busy) uart_tx_start <= 1'b0; end
    end

    always_comb begin
        if (!pll_lock)              uart_tx_data = 8'h4C; // 'L'
        else if (!sys_rst_n)        uart_tx_data = 8'h52; // 'R'
        else if (!write_level_done) uart_tx_data = 8'h57; // 'W'
        // Outputs 'C' (rclksel=0), 'D'(1), 'E'(2), 'F'(3), 'G'(4), 'H'(5), 'I'(6), 'J'(7)
        else if (!read_calib_done)  uart_tx_data = 8'h43 + {5'b00000, dbg_rclksel}; 
        else if (state == PASS)     uart_tx_data = 8'h50; // 'P'
        else if (state == FAIL)     uart_tx_data = 8'h46; // 'F'
        else                        uart_tx_data = 8'h54; // 'T'
    end

    // CDC FIX: Register the data on the 27MHz clock so it is stable when tx_start fires
    logic [7:0] tx_data_stable;
    always_ff @(posedge clk) begin
        tx_data_stable <= uart_tx_data;
    end

    uart_tx u_tx (.clk(clk), .rst_n(sys_rst_n), .tx_start(uart_tx_start), .tx_data(tx_data_stable), .tx_pin(uart_tx_out), .tx_busy(uart_tx_busy));
endmodule
