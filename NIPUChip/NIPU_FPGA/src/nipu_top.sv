// ============================================================================
// nipu_top - full NIPU SoC top: PLL, reset, UART host interface, hybrid
//            BRAM/DDR3 memory, DMA and the neural-network MAC array.
//
// Purpose:
//   Top level used for the DDR3-backed NIPU build. It brings up the PLL and
//   reset, exposes a UART packet interface to the host, maps a hybrid address
//   space onto on-chip BSRAM and external DDR3 SDRAM, runs the DMA that moves
//   operands/results between memory and the MAC array, and implements a read
//   engine that streams memory contents (or debug probes) back over UART.
//
// Host packet format (UART):
//   0xAA | addr[31:24] | addr[23:16] | addr[15:8] | addr[7:0] | data[15:8] | data[7:0]
//   addr[17:16] selects the operation (OP_WRITE/OP_START/OP_READ/OP_CONFIG).
//
// Memory map (word addresses):
//   < 32K words (addr[26:15] == 0) -> on-chip BSRAM scratchpad.
//   >= 32K words                  -> external DDR3 SDRAM.
//   Read address 0x3FFE           -> debug probe (internal signals, not memory).
//
// Key inputs/outputs:
//   clk            - input clock for the PLL.
//   uart_rx_in     - host serial input.
//   uart_tx_out    - host serial output.
//   DDR3_*         - external DDR3 SDRAM pins (address, bank, control, clock,
//                    data mask, bidirectional DQ/DQS).
//
// Algorithm / flow:
//   1. Gowin_rPLL generates 400 MHz (and 400 MHz 90 deg) for the DDR3 PHY and
//      100 MHz for the controller/logic; BUFGs distribute them.
//   2. A reset counter holds sys_rst_n low for 100k clocks after PLL lock.
//   3. UART RX feeds a packet parser that decodes addr/data and dispatches
//      OP_WRITE (memory write), OP_START (launch DMA + MAC), OP_READ (read
//      engine) or OP_CONFIG (precision config register).
//   4. A hybrid decoder routes each access to bram_ctrl or ddr3_controller.
//   5. The DMA moves A/B operands into the network and C results back out;
//      the read engine streams 32-word blocks as hex ASCII + CR/LF and sends
//      a periodic status letter when idle.
// ============================================================================
import nipu_pkg::*;
module nipu_top (
    input  logic clk, input  logic uart_rx_in, output logic uart_tx_out, // host clock / serial in / serial out
    output logic [13:0] DDR3_A, output logic [2:0] DDR3_BA,              // DDR3 row/col address, bank address
    output logic DDR3_nCS, DDR3_nRAS, DDR3_nCAS, DDR3_nWE,               // DDR3 command pins (active low)
    output logic DDR3_CK, DDR3_CKE, DDR3_ODT, DDR3_nRESET,               // DDR3 clock, clock enable, ODT, reset
    output logic [1:0] DDR3_DM, inout wire [15:0] DDR3_DQ, inout wire [1:0] DDR3_DQS // data mask, data, data strobes
);
    wire clk_100m_pll, clk_400m_pll, clk_400m_90_pll, pll_lock; // raw PLL outputs + lock flag
    wire clk_100m, clk_400m, clk_400m_90;                       // buffered clocks
    Gowin_rPLL u_pll (.clkout(clk_400m_pll), .clkoutp(clk_400m_90_pll), .lock(pll_lock), .clkoutd(clk_100m_pll), .clkin(clk)); // 400 MHz, 400 MHz 90deg, 100 MHz, lock
    // Route the PLL clocks through the global clock network, exactly like
    // ddr3_test_top - without BUFGs the DDR3 DQS/IDES8 clocking is unreliable.
    BUFG bufg_400m   (.I(clk_400m_pll),    .O(clk_400m));    // 400 MHz PHY clock
    BUFG bufg_400m90 (.I(clk_400m_90_pll), .O(clk_400m_90)); // 90deg clock for DQS capture
    BUFG bufg_100m   (.I(clk_100m_pll),    .O(clk_100m));    // 100 MHz controller clock

    logic [18:0] rst_cnt = 0; logic sys_rst_n;               // reset counter / active-low system reset
    always_ff @(posedge clk_100m or negedge pll_lock) begin
        if (!pll_lock) begin rst_cnt <= 0; sys_rst_n <= 1'b0; end          // PLL unlocked: hold reset
        else if (rst_cnt < 19'd100_000) begin rst_cnt <= rst_cnt + 1; sys_rst_n <= 1'b0; end // stretch reset 100k cycles
        else sys_rst_n <= 1'b1;                                             // release reset
    end

    logic [7:0] rx_data; logic rx_valid;                     // received byte + valid strobe
    uart_rx #(.CLK_FREQ(33_190_000), .BAUD_RATE(115_200)) u_rx ( // host UART receiver, 115200 baud
        .clk(clk_100m), .rst_n(sys_rst_n), .rx_pin(uart_rx_in), .rx_data(rx_data), .rx_valid(rx_valid)
    );

    logic ddr3_rd, ddr3_wr; logic [26:0] ddr3_addr; logic [15:0] ddr3_din, ddr3_dout; // unified memory port
    logic ddr3_data_ready, ddr3_busy, write_level_done, read_calib_done;             // handshake + calibration status
    logic [2:0] rclksel_dbg; logic [1:0] rclkpos_dbg;                                // read-capture clock tuning (debug)

    // Hybrid memory map: addresses below 32K words live in on-chip BSRAM
    // (fast scratchpad, no calibration); higher addresses go to DDR3 SDRAM
    // (bulk storage).
    wire sel_bram = (ddr3_addr[26:15] == 12'd0);         // 1 -> BSRAM, 0 -> DDR3
    wire bram_rd = ddr3_rd && sel_bram;                  // route read to BSRAM only
    wire bram_wr = ddr3_wr && sel_bram;                  // route write to BSRAM only
    logic [15:0] bram_dout; logic bram_ready, bram_busy; // BSRAM response
    logic [15:0] sdram_dout; logic sdram_ready, sdram_busy; // DDR3 response
    assign ddr3_dout       = sel_bram ? bram_dout  : sdram_dout;  // mux read data
    assign ddr3_data_ready = sel_bram ? bram_ready : sdram_ready; // mux ready
    assign ddr3_busy       = sel_bram ? bram_busy  : sdram_busy;  // mux busy

    bram_ctrl u_bram (                                   // BSRAM controller for the lower 32K words
        .pclk(clk_100m), .fclk(clk_400m), .ck(clk_400m_90), .resetn(sys_rst_n), // clocks + reset
        .rd(bram_rd), .wr(bram_wr), .refresh(1'b0), .ack(mem_ack),              // no refresh needed for SRAM
        .addr(ddr3_addr),                                                      // shared word address
        .din(ddr3_din), .dout(bram_dout),
        .data_ready(bram_ready), .busy(bram_busy),
        .write_level_done(), .read_calib_done()           // calibration outputs unused for BSRAM
    );

    // DDR3 SDRAM for the upper address space. The MAC operand/result storage
    // remains on-chip BSRAM inside `network` (a_mem/b_mem/c_reg).
    ddr3_controller #(.ROW_WIDTH(14), .COL_WIDTH(10)) u_ddr3 ( // 14-bit row, 10-bit column DDR3
        .pclk(clk_100m), .fclk(clk_400m), .ck(clk_400m_90), .resetn(sys_rst_n),
        .rd(ddr3_rd && !sel_bram), .wr(ddr3_wr && !sel_bram), .refresh(1'b0), .addr(ddr3_addr), // upper space only
        .din(ddr3_din), .dout(sdram_dout), .dout128(),        // 16-bit view; 128-bit output unused
        .data_ready(sdram_ready), .busy(sdram_busy),
        .write_level_done(write_level_done), .wstep(),        // expose write-leveling status
        .read_calib_done(read_calib_done),
        .rclkpos(rclkpos_dbg), .rclksel(rclksel_dbg), .debug(), // read clock tuning observed by status
        .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS),
        .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
        .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_nWE(DDR3_nWE), .DDR3_nCS(DDR3_nCS),
        .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_nRESET(DDR3_nRESET),
        .DDR3_DM(DDR3_DM), .DDR3_ODT(DDR3_ODT)
    );

    logic dma_start, dma_done, net_we, net_sel, net_start, net_done; // DMA + network control
    wire mem_busy;   // memory port busy: controller busy OR the UART read engine owns it
    logic [3:0] net_addr; logic [15:0] net_wdata; logic [511:0] net_c_mem; // MAC operand write port + result
    logic [26:0] dma_src_addr, dma_addr; logic dma_wr, dma_rd; logic [15:0] dma_din; // DMA memory port
    // Debug observability: reading address 0x3FFE returns internal probe words
    logic [15:0] dbg_a0, dbg_b0, dbg_rb0; logic [31:0] dbg_c0; // probes: A, B, DMA buffer word, C
    logic [3:0] dma_state; logic [2:0] net_state;             // probes: DMA / network FSM states
    logic [5:0] dma_idx; logic dma_cap;                       // probes: DMA word index / capture strobe
    logic dma_mis; logic cap_frozen;                          // read mismatch / capture frozen
    logic dma_abort;                                          // DMA abandoned a stuck job
    logic cmd_clear;                                          // explicit host CLEAR command
    logic dma_rd_ok;                                          // the DMA's last read really reached the controller
    // second network/DMA pair (selected by CONFIG 0x4E01)
    logic dma1_start, dma1_done, net1_we, net1_sel, net1_start, net1_done;
    logic [3:0] net1_addr; logic [15:0] net1_wdata; logic [511:0] net1_c_mem;
    logic [26:0] dma1_src_addr, dma1_addr; logic dma1_wr, dma1_rd; logic [15:0] dma1_din;
    logic [3:0] dma1_state; logic [5:0] dma1_idx; logic dma1_cap, dma1_mis, dma1_abort, dma1_rd_ok;
    logic [15:0] dma1_rb0;
    wire  dma1_data_ready = ddr3_data_ready && dma1_rd_ok;
    wire  net1_rst_n = sys_rst_n && !dma1_abort && !cmd_clear;
    wire  dma1_rst_n = sys_rst_n && !cmd_clear;
    wire  mem_busy1 = mem_busy || (dma_state != 4'd0);
    wire  dma_data_ready = ddr3_data_ready && dma_rd_ok;       // so it never consumes the engine's data
    wire  net_rst_n = sys_rst_n && !dma_abort && !cmd_clear;   // reset the network with the DMA
    wire  dma_rst_n = sys_rst_n && !cmd_clear;

    dma u_dma (                                          // moves operands/results between memory and MACs
        .clk_100m(clk_100m), .sys_rst_n(dma_rst_n), .start(dma_start), .src_addr(dma_src_addr), .done(dma_done),
        .ddr3_wr(dma_wr), .ddr3_rd(dma_rd), .ddr3_addr(dma_addr), .ddr3_din(dma_din), // memory side
        .ddr3_dout(ddr3_dout), .ddr3_data_ready(dma_data_ready), .ddr3_busy(mem_busy),
        .net_we(net_we), .net_sel(net_sel), .net_addr(net_addr), .net_wdata(net_wdata), // MAC side
        .net_c_mem(net_c_mem), .net_start(net_start), .net_done(net_done),
        .dbg_rb0(dbg_rb0), .dbg_state(dma_state), .dbg_idx(dma_idx), .dbg_cap(dma_cap), .dbg_mis(dma_mis), .job_abort(dma_abort)
    );

    dma u_dma1 (
        .clk_100m(clk_100m), .sys_rst_n(dma1_rst_n), .start(dma1_start), .src_addr(dma1_src_addr), .done(dma1_done),
        .ddr3_wr(dma1_wr), .ddr3_rd(dma1_rd), .ddr3_addr(dma1_addr), .ddr3_din(dma1_din),
        .ddr3_dout(ddr3_dout), .ddr3_data_ready(dma1_data_ready), .ddr3_busy(mem_busy1),
        .net_we(net1_we), .net_sel(net1_sel), .net_addr(net1_addr), .net_wdata(net1_wdata),
        .net_c_mem(net1_c_mem), .net_start(net1_start), .net_done(net1_done),
        .dbg_rb0(dma1_rb0), .dbg_state(dma1_state), .dbg_idx(dma1_idx), .dbg_cap(dma1_cap), .dbg_mis(dma1_mis), .job_abort(dma1_abort)
    );

    // second MAC array: float-only (network 0 is integer-only), so each MAC
    // carries a single datapath and both precisions are still available
    network #(.USE_FLOAT(1'b1), .INT_EN(1'b0), .FLOAT_ROWS(1)) u_network1 (
        .clk(clk_100m), .rst_n(net1_rst_n), .cfg(cfg_reg), .act_param(act_param),
        .host_we(net1_we), .host_sel(net1_sel), .host_addr(net1_addr), .host_wdata(net1_wdata),
        .start(net1_start), .c_mem(net1_c_mem), .done(net1_done),
        .dbg_a0(), .dbg_b0(), .dbg_c0(), .dbg_state()
    );

    // Runtime precision config (OP_CONFIG packet). Default: INT12.
    logic [15:0] cfg_reg;
    logic [127:0] act_param;   // activation table: 4 segments x {shift, offset}
    logic cfg_stable;   // 1: the mode persists (stabilised); 0: one-shot (unstabilised)
    logic target;       // 0: network/DMA pair 0 (int), 1: pair 1 (float)
    // Both MAC paths are built; cfg[0] selects int vs float at runtime.
    // Int-only build (IN1-IN16 sweep): USE_FLOAT(0), INT_EN(1)  -> fits GW2A-18C
    // Float build  (FP4-BF16 sweep)   : USE_FLOAT(1), INT_EN(0)
    network #(.USE_FLOAT(1'b0), .INT_EN(1'b1), .FLOAT_ROWS(0)) u_network ( // MAC array
        .clk(clk_100m), .rst_n(net_rst_n), .cfg(cfg_reg), .act_param(act_param),      // runtime precision + activation select
        .host_we(net_we), .host_sel(net_sel), .host_addr(net_addr), .host_wdata(net_wdata), // operand load port
        .start(net_start), .c_mem(net_c_mem), .done(net_done), // compute handshake
        .dbg_a0(dbg_a0), .dbg_b0(dbg_b0), .dbg_c0(dbg_c0), .dbg_state(net_state)      // internal probes
    );

    // UART Packet Parser
    typedef enum logic [3:0] {IDLE, ADDR0, ADDR1, ADDR2, ADDR3, DATA0, DATA1, EXEC,
                             STREAM_CNT0, STREAM_CNT1, STREAM_D0, STREAM_D1} state_t; // byte-level packet FSM
    state_t state;
    logic [31:0] pkt_addr; logic [15:0] pkt_data;              // decoded address / data
    logic [15:0] stream_cnt;                                    // words left in a bulk stream
    logic [26:0] stream_addr;                                   // next word address in the stream
    logic [7:0]  stream_byte;                                   // first byte of the word being assembled
    wire  [26:0] clean_addr = {pkt_addr[26:18], 2'b00, pkt_addr[15:0]}; // drop op bits [17:16], keep word address
    logic read_req_flag; logic [26:0] read_addr;               // pending read request
    logic uart_wr; logic [26:0] uart_addr; logic [15:0] uart_din; // UART-initiated write command
    logic [15:0] rx_gap;                                         // cycles since the last received byte

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin 
            state <= IDLE; dma_start <= 0; uart_wr <= 0; read_req_flag <= 0; // clear all command strobes
            cfg_reg <= 16'h0018;   // INT12 default
            act_param <= 128'd0;   // activation table: all segments -> 0
            cfg_stable <= 1'b0;    // unstabilised by default
            target <= 1'b0;
            rx_gap <= 0;
        end else begin
            dma_start <= 0; dma1_start <= 0; uart_wr <= 0; read_req_flag <= 0; cmd_clear <= 0;      // strobes default low each cycle
            // unstabilised mode: the precision selection and the activation
            // table apply to one run only, then revert to the defaults
            // (the binary-read bit 14 is a link setting and is kept)
            if (dma_done && !cfg_stable) begin
                cfg_reg   <= {1'b0, cfg_reg[14], 14'h0018};
                act_param <= 128'd0;
            end
            // Inter-byte timeout: if the host cuts a packet short (e.g. closes
            // the port mid-packet) the parser would stay out of phase forever,
            // because every packet is 7 bytes (7 = 0 mod 7 never resyncs).
            if (rx_valid) rx_gap <= 0;
            else if (rx_gap != 16'hFFFF) rx_gap <= rx_gap + 16'd1;
            if (state != IDLE && rx_gap > 16'd20000) state <= IDLE;
            else case (state)
                IDLE: if (rx_valid && rx_data == 8'hAA) state <= ADDR0; // 0xAA starts a packet
                ADDR0: if (rx_valid) begin pkt_addr[31:24] <= rx_data; state <= ADDR1; end // address MSB
                ADDR1: if (rx_valid) begin pkt_addr[23:16] <= rx_data; state <= ADDR2; end
                ADDR2: if (rx_valid) begin pkt_addr[15:8]  <= rx_data; state <= ADDR3; end
                ADDR3: if (rx_valid) begin pkt_addr[7:0]   <= rx_data; state <= DATA0; end // address LSB
                DATA0: if (rx_valid) begin pkt_data[15:8]  <= rx_data; state <= DATA1; end // data MSB
                DATA1: if (rx_valid) begin pkt_data[7:0]   <= rx_data; state <= EXEC; end  // data LSB
                EXEC: begin
                    case (pkt_addr[17:16])                        // opcode field selects the action
                        OP_WRITE: begin
                            // Only issue once DDR3 calibration is done; during init the
                            // controller ignores rd/wr and busy stays low, so early
                            // commands would be silently dropped.
                            if (!ddr3_busy && (read_calib_done || clean_addr[26:15] == 0)) begin uart_addr <= clean_addr; uart_din <= pkt_data; uart_wr <= 1; end
                            state <= IDLE;   // never park in EXEC: drop unservable commands (host retries)
                        end
                        OP_START: begin
                            // DMA may start once DDR3 is calibrated, or for a BSRAM-only
                            // source below the reserved top addresses.
                            if (read_calib_done || (clean_addr[26:15] == 0 && clean_addr[14:0] < 15'd32737)) begin
                                if (target) begin dma1_src_addr <= clean_addr; dma1_start <= 1; end
                                else        begin dma_src_addr  <= clean_addr; dma_start  <= 1; end
                            end
                            state <= IDLE;   // never park in EXEC: drop unservable commands (host retries)
                        end
                        OP_CONFIG: begin
                            if (pkt_data == 16'hB10B) begin
                                // bulk write: a count and that many raw words
                                // follow, written to consecutive addresses
                                stream_addr <= clean_addr;
                                state <= STREAM_CNT0;
                            end else begin
                                if (pkt_data == 16'hC1EA)      cmd_clear  <= 1;  // explicit CLEAR
                                else if (pkt_data == 16'hA5A5) cfg_stable <= 1'b1; // stabilised mode
                                else if (pkt_data == 16'h5A5A) cfg_stable <= 1'b0; // unstabilised mode
                                else if (pkt_data == 16'h4E00) target <= 1'b0;     // select int pair
                                else if (pkt_data == 16'h4E01) target <= 1'b1;     // select float pair
                                else if (clean_addr[15:8] == 8'hAC)                // activation table entry
                                    act_param[clean_addr[6:4]*16 +: 16] <= pkt_data;
                                else cfg_reg <= pkt_data;
                                state <= IDLE;
                            end
                        end
                        OP_READ: if (dma_state == 4'd0) begin read_addr <= clean_addr; read_req_flag <= 1; state <= IDLE; end // only while the DMA is idle
                                 else state <= IDLE;   // host retries the read
                    endcase
                end
                STREAM_CNT0: if (rx_valid) begin stream_cnt[15:8] <= rx_data; state <= STREAM_CNT1; end
                STREAM_CNT1: if (rx_valid) begin
                    stream_cnt[7:0] <= rx_data;
                    state <= ({stream_cnt[15:8], rx_data} == 16'd0) ? IDLE : STREAM_D0;
                end
                STREAM_D0: if (rx_valid) begin stream_byte <= rx_data; state <= STREAM_D1; end
                STREAM_D1: if (rx_valid) begin
                    uart_addr <= stream_addr;
                    uart_din  <= {stream_byte, rx_data};
                    uart_wr   <= 1;
                    stream_addr <= stream_addr + 27'd1;
                    stream_cnt  <= stream_cnt - 16'd1;
                    state <= (stream_cnt == 16'd1) ? IDLE : STREAM_D0;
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
    typedef enum logic [2:0] {R_IDLE, R_WAIT_IDLE, R_WAIT_BUSY, R_WAIT_DATA, R_CAPTURE, R_TX_SETUP, R_TX_WAIT, R_TX_NEXT} rstate_t; // read/stream FSM
    rstate_t rstate;
    logic [5:0] r_idx;                     // 0..31 word index within a 32-word block
    logic [5:0] cap_cnt;                   // burst-latency counter
    logic [15:0] r_buffer [0:31];          // captured block
    logic [3:0] tx_nibble_idx;             // 0..3 hex nibbles, 4 = CR, 5 = LF
    logic uart_tx_start; logic [7:0] uart_tx_data; logic uart_tx_busy; // TX handshake
    logic rd_pulse;                       // DDR3 read strobe
    logic [22:0] st_timer;                 // ~50 ms status timer at 100 MHz
    logic status_en;                      // gates the periodic status letters
    logic [15:0] r_wdog;                  // stuck-state watchdog counter

    wire uart_read_active = (rstate != R_IDLE); // read engine owns the memory port while active
    assign mem_busy = ddr3_busy || uart_read_active; // the DMA must not touch the port meanwhile
    // ack for the BSRAM read handshake: whoever captures the data consumes it
    wire mem_ack = dma_cap || (rstate == R_CAPTURE && cap_cnt == 6'd30);

    // Track whether the DMA's most recent read command was actually issued
    // (it is masked while the read engine owns the mux). Only then may the
    // DMA consume data_ready - otherwise it would capture the engine's data.
    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n)           dma_rd_ok  <= 1'b0;
        else if (dma_rd)          dma_rd_ok  <= !uart_read_active;
        else if (dma_data_ready)  dma_rd_ok  <= 1'b0;
    end
    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n)           dma1_rd_ok <= 1'b0;
        else if (dma1_rd)         dma1_rd_ok <= !uart_read_active && (dma_state == 4'd0);
        else if (dma1_data_ready) dma1_rd_ok <= 1'b0;
    end
    assign ddr3_wr = uart_read_active ? 1'b0 : (uart_wr | dma_wr | dma1_wr); // writes from UART or a DMA
    assign ddr3_rd = uart_read_active ? rd_pulse : (dma_rd | dma1_rd);       // reads from engine or a DMA
    assign ddr3_addr = uart_read_active ? (read_addr + r_idx) : uart_wr ? uart_addr : (dma_rd || dma_wr) ? dma_addr : dma1_addr; // port address mux
    assign ddr3_din = uart_wr ? uart_din : dma_wr ? dma_din : dma1_din;      // write data mux

    // Debug capture: records every change of the memory/DMA/read-engine
    // handshake into a 512-entry circular buffer, readable at 0x3C00..0x3DFF
    // (one 32-word block per read). Each entry is
    // {ddr3_rd, data_ready, mem_busy, dma_state[3:0], rstate[2:0]}.
    logic [9:0] cap_sample, cap_sample_q;
    logic [9:0] cap_mem [0:127];
    logic [6:0] cap_wr;
    assign cap_sample = {ddr3_rd, ddr3_data_ready, mem_busy, dma_state, rstate};
    always_ff @(posedge clk_100m) begin
        cap_sample_q <= cap_sample;
        // only record while a DMA job is active, so the 512 entries hold the
        // job's history and are not flushed by later debug reads
        if (cap_sample != cap_sample_q && dma_state != 4'd0) begin
            cap_mem[cap_wr] <= cap_sample;
            cap_wr <= cap_wr + 7'd1;
        end
    end
    wire cap_read = (read_addr >= 27'h3C00) && (read_addr < 27'h3E00);
    wire [7:0] cap_idx = {1'b0, read_addr[6:0]} + {3'b0, r_idx[4:0]};
    // Data capture: the memory address and the data the DMA captured for every
    // operand read. Read the data at 0x3A00..0x3BFF and the address at
    // 0x3800..0x39FF (write pointer in probe word 10).
    logic [24:0] capd_mem [0:127];        // {ddr3_addr[8:0], ddr3_dout[15:0]}
    logic [6:0] capd_wr;
    // Freeze the captures at the first read mismatch so the buffer ends at
    // the moment of the fault; a host CLEAR re-arms it.
    always_ff @(posedge clk_100m) begin
        if (cmd_clear)       cap_frozen <= 1'b0;
        else if (dma_mis)    cap_frozen <= 1'b1;
    end
    always_ff @(posedge clk_100m) begin
        if (!cap_frozen && dma_cap) begin
            capd_mem[capd_wr] <= {ddr3_addr[8:0], ddr3_dout};
            capd_wr <= capd_wr + 7'd1;
        end
    end
    wire capd_lo = (read_addr >= 27'h3A00) && (read_addr < 27'h3C00);
    wire capd_hi = (read_addr >= 27'h3800) && (read_addr < 27'h3A00);

    // Debug probe: reading address 0x3FFE streams internal signals instead of memory
    wire dbg_read = (read_addr == 27'h0003FFE);
    logic [15:0] dbg_word;
    always_comb begin
        case (r_idx)                       // word index selects which probe to return
            6'd0:    dbg_word = dbg_a0;
            6'd1:    dbg_word = dbg_b0;
            6'd2:    dbg_word = dbg_c0[15:0];
            6'd3:    dbg_word = dbg_c0[31:16];
            6'd4:    dbg_word = dbg_rb0;
            6'd5:    dbg_word = cfg_reg;
            6'd6:    dbg_word = {12'b0, dma_state};
            6'd7:    dbg_word = {13'b0, net_state};
            6'd8:    dbg_word = {10'b0, rstate};
            6'd9:    dbg_word = {7'b0, cap_wr};
            6'd10:   dbg_word = {7'b0, capd_wr};
            6'd11:   dbg_word = {15'b0, cap_frozen};
            default: dbg_word = 16'hDEAD;   // marker for out-of-range probe
        endcase
    end
    wire [15:0] tx_word = dbg_read ? dbg_word
                       : cap_read ? {6'b0, cap_mem[cap_idx]}
                       : capd_lo  ? capd_mem[cap_idx][15:0]
                       : capd_hi  ? {7'b0, capd_mem[cap_idx][24:16]}
                       : r_buffer[r_idx];

    always_ff @(posedge clk_100m or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rstate <= R_IDLE; r_idx <= 0; tx_nibble_idx <= 0; rd_pulse <= 0; uart_tx_start <= 0; // reset FSM + strobes
            status_en <= 0; st_timer <= 0; r_wdog <= 0;
        end else begin            uart_tx_start <= 0; rd_pulse <= 0; // strobes are 1-cycle pulses
            case (rstate)
                R_IDLE: begin
                    if (read_req_flag && (read_calib_done || (read_addr[26:15] == 0 && read_addr[14:0] < 15'd32737))) begin r_idx <= 0; status_en <= 0; rstate <= R_WAIT_IDLE; end // accept a read request
                    else if (status_en) begin
                        st_timer <= st_timer + 1;              // free-running idle timer
                        if (st_timer == 23'd5_000_000) begin   // 5M cycles = 50 ms at 100 MHz
                            st_timer <= 0;
                            if (!uart_tx_busy) begin uart_tx_start <= 1; uart_tx_data <= status_char; end // send status letter
                        end
                    end
                end
                R_WAIT_IDLE: if (!ddr3_busy) begin rd_pulse <= 1; r_wdog <= 0; rstate <= R_WAIT_BUSY; end // memory free: issue read
                    else if (r_wdog > 16'd5000) begin r_wdog <= 0; rstate <= R_IDLE; end // watchdog: drop the request, host retries
                    else r_wdog <= r_wdog + 16'd1;
                R_WAIT_BUSY: if (ddr3_busy) rstate <= R_WAIT_DATA;                        // wait for controller to accept
                    else if (r_wdog > 16'd200) begin r_wdog <= 0; rstate <= R_IDLE; end     // watchdog: lost request
                    else r_wdog <= r_wdog + 16'd1;
                R_WAIT_DATA: if (ddr3_data_ready) begin
                    // data_ready marks the command pipeline slot, not valid read
                    // data: the DDR3 burst (CL + SERDES) lands ~14 cycles later
                    // and the IDES8 deserializers keep shifting during it.
                    // Wait for the burst to finish before capturing dout.
                    cap_cnt <= 0; r_wdog <= 0; rstate <= R_CAPTURE;
                end else if (r_wdog > 16'd200) begin r_wdog <= 0; rstate <= R_IDLE; end
                else r_wdog <= r_wdog + 16'd1;
                R_CAPTURE: begin
                    cap_cnt <= cap_cnt + 1;
                    if (cap_cnt == 6'd30) begin                // burst latency elapsed: dout valid
                        r_buffer[r_idx] <= ddr3_dout;
                        if (r_idx == 31) begin r_idx <= 0; tx_nibble_idx <= 0; rstate <= R_TX_SETUP; end // block complete -> transmit
                        else begin r_idx <= r_idx + 1; rstate <= R_WAIT_IDLE; end // fetch the next word
                    end
                end
                R_TX_SETUP: begin
                    if (!uart_tx_busy) begin
                        uart_tx_start <= 1;
                        if (cfg_reg[14]) uart_tx_data <= (tx_nibble_idx == 0) ? tx_word[15:8] : tx_word[7:0]; // binary mode: 2 raw bytes
                        else if (tx_nibble_idx < 4) uart_tx_data <= hex2ascii(tx_word[(3-tx_nibble_idx)*4 +: 4]); // hex digits, MSB first
                        else if (tx_nibble_idx == 4) uart_tx_data <= 8'h0D; // CR
                        else uart_tx_data <= 8'h0A;                         // LF
                        rstate <= R_TX_WAIT;
                    end
                end
                R_TX_WAIT: begin
                    uart_tx_start <= 0;
                    if (uart_tx_busy) begin r_wdog <= 0; rstate <= R_TX_NEXT; end // wait until TX accepts the byte
                    else if (r_wdog > 16'd20000) begin r_wdog <= 0; rstate <= R_TX_SETUP; end
                    else r_wdog <= r_wdog + 16'd1;
                end
                R_TX_NEXT: begin
                    if (!uart_tx_busy) begin
                        r_wdog <= 0;
                        if (tx_nibble_idx == (cfg_reg[14] ? 4'd1 : 4'd5)) begin // last char of the word sent
                            tx_nibble_idx <= 0;
                            if (r_idx == 31) rstate <= R_IDLE;  // block finished
                            else begin r_idx <= r_idx + 1; rstate <= R_TX_SETUP; end // next word
                        end else begin
                            tx_nibble_idx <= tx_nibble_idx + 1; // next nibble / CR / LF
                            rstate <= R_TX_SETUP;
                        end
                    end else if (r_wdog > 16'd20000) begin r_wdog <= 0; rstate <= R_TX_SETUP; end
                    else r_wdog <= r_wdog + 16'd1;
                end
            endcase
        end
    end

    uart_tx #(.CLK_FREQ(33_190_000), .BAUD_RATE(115_200)) u_tx ( // host UART transmitter
        .clk(clk_100m), .rst_n(sys_rst_n),
        .tx_start(uart_tx_start), .tx_data(uart_tx_data),
        .tx_pin(uart_tx_out), .tx_busy(uart_tx_busy)
    );
endmodule
