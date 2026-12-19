module nipu_top (
	clk,
	uart_rx_in,
	uart_tx_out,
	DDR3_A,
	DDR3_BA,
	DDR3_nCS,
	DDR3_nRAS,
	DDR3_nCAS,
	DDR3_nWE,
	DDR3_CK,
	DDR3_CKE,
	DDR3_ODT,
	DDR3_nRESET,
	DDR3_DM,
	DDR3_DQ,
	DDR3_DQS
);
	input wire clk;
	input wire uart_rx_in;
	output wire uart_tx_out;
	output wire [13:0] DDR3_A;
	output wire [2:0] DDR3_BA;
	output wire DDR3_nCS;
	output wire DDR3_nRAS;
	output wire DDR3_nCAS;
	output wire DDR3_nWE;
	output wire DDR3_CK;
	output wire DDR3_CKE;
	output wire DDR3_ODT;
	output wire DDR3_nRESET;
	output wire [1:0] DDR3_DM;
	inout wire [15:0] DDR3_DQ;
	inout wire [1:0] DDR3_DQS;
	wire clk_100m;
	wire clk_400m;
	wire clk_400m_90;
	wire pll_lock;
	Gowin_rPLL u_pll(
		.clkout(clk_400m),
		.clkoutp(clk_400m_90),
		.lock(pll_lock),
		.clkoutd(clk_100m),
		.clkin(clk)
	);
	reg [18:0] rst_cnt = 0;
	reg sys_rst_n;
	always @(posedge clk_100m or negedge pll_lock)
		if (!pll_lock) begin
			rst_cnt <= 0;
			sys_rst_n <= 1'b0;
		end
		else if (rst_cnt < 19'd100000) begin
			rst_cnt <= rst_cnt + 1;
			sys_rst_n <= 1'b0;
		end
		else
			sys_rst_n <= 1'b1;
	wire [7:0] rx_data;
	wire rx_valid;
	uart_rx #(
		.CLK_FREQ(100000000),
		.BAUD_RATE(115200)
	) u_rx(
		.clk(clk_100m),
		.rst_n(sys_rst_n),
		.rx_pin(uart_rx_in),
		.rx_data(rx_data),
		.rx_valid(rx_valid)
	);
	wire ddr3_rd;
	wire ddr3_wr;
	wire [26:0] ddr3_addr;
	wire [15:0] ddr3_din;
	wire [15:0] ddr3_dout;
	wire ddr3_data_ready;
	wire ddr3_busy;
	wire write_level_done;
	wire read_calib_done;
	ddr3_controller #(
		.ROW_WIDTH(14),
		.COL_WIDTH(10)
	) u_ddr3(
		.pclk(clk_100m),
		.fclk(clk_400m),
		.ck(clk_400m_90),
		.resetn(sys_rst_n),
		.rd(ddr3_rd),
		.wr(ddr3_wr),
		.refresh(1'b0),
		.addr(ddr3_addr),
		.din(ddr3_din),
		.dout(ddr3_dout),
		.dout128(),
		.data_ready(ddr3_data_ready),
		.busy(ddr3_busy),
		.write_level_done(write_level_done),
		.wstep(),
		.read_calib_done(read_calib_done),
		.rclkpos(),
		.rclksel(),
		.debug(),
		.DDR3_DQ(DDR3_DQ),
		.DDR3_DQS(DDR3_DQS),
		.DDR3_A(DDR3_A),
		.DDR3_BA(DDR3_BA),
		.DDR3_nRAS(DDR3_nRAS),
		.DDR3_nCAS(DDR3_nCAS),
		.DDR3_nWE(DDR3_nWE),
		.DDR3_nCS(DDR3_nCS),
		.DDR3_CK(DDR3_CK),
		.DDR3_CKE(DDR3_CKE),
		.DDR3_nRESET(DDR3_nRESET),
		.DDR3_DM(DDR3_DM),
		.DDR3_ODT(DDR3_ODT)
	);
	reg dma_start;
	wire dma_done;
	wire net_we;
	wire net_sel;
	wire net_start;
	wire net_done;
	wire [3:0] net_addr;
	wire [15:0] net_wdata;
	wire [511:0] net_c_mem;
	reg [26:0] dma_src_addr;
	wire [26:0] dma_addr;
	wire dma_wr;
	wire dma_rd;
	wire [15:0] dma_din;
	dma u_dma(
		.clk_100m(clk_100m),
		.sys_rst_n(sys_rst_n),
		.start(dma_start),
		.src_addr(dma_src_addr),
		.done(dma_done),
		.ddr3_wr(dma_wr),
		.ddr3_rd(dma_rd),
		.ddr3_addr(dma_addr),
		.ddr3_din(dma_din),
		.ddr3_dout(ddr3_dout),
		.ddr3_data_ready(ddr3_data_ready),
		.ddr3_busy(ddr3_busy),
		.net_we(net_we),
		.net_sel(net_sel),
		.net_addr(net_addr),
		.net_wdata(net_wdata),
		.net_c_mem(net_c_mem),
		.net_start(net_start),
		.net_done(net_done)
	);
	network #(.USE_FLOAT(1'b0)) u_network(
		.clk(clk_100m),
		.rst_n(sys_rst_n),
		.cfg(16'h0018),
		.host_we(net_we),
		.host_sel(net_sel),
		.host_addr(net_addr),
		.host_wdata(net_wdata),
		.start(net_start),
		.c_mem(net_c_mem),
		.done(net_done)
	);
	reg [2:0] state;
	reg [31:0] pkt_addr;
	reg [15:0] pkt_data;
	wire [26:0] clean_addr = {pkt_addr[26:18], 2'b00, pkt_addr[15:0]};
	reg read_req_flag;
	reg [26:0] read_addr;
	reg uart_wr;
	reg [26:0] uart_addr;
	reg [15:0] uart_din;
	reg write_pending;
	always @(posedge clk_100m or negedge sys_rst_n)
		if (!sys_rst_n)
			write_pending <= 1'b0;
		else if (uart_wr)
			write_pending <= 1'b1;
		else if (write_pending && !ddr3_busy)
			write_pending <= 1'b0;
	always @(posedge clk_100m or negedge sys_rst_n)
		if (!sys_rst_n) begin
			state <= 3'd0;
			dma_start <= 0;
			uart_wr <= 0;
			read_req_flag <= 0;
		end
		else begin
			dma_start <= 0;
			uart_wr <= 0;
			read_req_flag <= 0;
			case (state)
				3'd0:
					if ((rx_valid && (rx_data == 8'haa)) && read_calib_done)
						state <= 3'd1;
				3'd1:
					if (rx_valid) begin
						pkt_addr[31:24] <= rx_data;
						state <= 3'd2;
					end
				3'd2:
					if (rx_valid) begin
						pkt_addr[23:16] <= rx_data;
						state <= 3'd3;
					end
				3'd3:
					if (rx_valid) begin
						pkt_addr[15:8] <= rx_data;
						state <= 3'd4;
					end
				3'd4:
					if (rx_valid) begin
						pkt_addr[7:0] <= rx_data;
						state <= 3'd5;
					end
				3'd5:
					if (rx_valid) begin
						pkt_data[15:8] <= rx_data;
						state <= 3'd6;
					end
				3'd6:
					if (rx_valid) begin
						pkt_data[7:0] <= rx_data;
						state <= 3'd7;
					end
				3'd7:
					case (pkt_addr[17:16])
						2'b00:
							if (!ddr3_busy) begin
								uart_addr <= clean_addr;
								uart_din <= pkt_data;
								uart_wr <= 1;
								state <= 3'd0;
							end
						2'b01: begin
							dma_src_addr <= clean_addr;
							dma_start <= 1;
							state <= 3'd0;
						end
						2'b11: state <= 3'd0;
						2'b10: begin
							read_addr <= clean_addr;
							read_req_flag <= 1;
							state <= 3'd0;
						end
					endcase
			endcase
		end
	reg [2:0] rstate;
	reg [5:0] r_idx;
	reg [7:0] rd_timeout;
	reg [15:0] r_buffer [0:31];
	reg [3:0] tx_nibble_idx;
	reg uart_tx_start;
	reg [7:0] uart_tx_data;
	wire uart_tx_busy;
	reg rd_pulse;
	wire uart_read_active = rstate != 3'd0;
	assign ddr3_wr = (uart_read_active ? 1'b0 : uart_wr | dma_wr);
	assign ddr3_rd = (uart_read_active ? rd_pulse : dma_rd);
	assign ddr3_addr = (uart_read_active ? read_addr + r_idx : (uart_wr | write_pending ? uart_addr : dma_addr));
	assign ddr3_din = (uart_wr | write_pending ? uart_din : dma_din);
	function automatic [7:0] nipu_pkg_hex2ascii;
		input reg [3:0] n;
		nipu_pkg_hex2ascii = (n < 10 ? 8'h30 + n : (8'h41 + n) - 10);
	endfunction
	always @(posedge clk_100m or negedge sys_rst_n)
		if (!sys_rst_n) begin
			rstate <= 3'd0;
			r_idx <= 0;
			rd_timeout <= 0;
			tx_nibble_idx <= 0;
			rd_pulse <= 0;
			uart_tx_start <= 0;
		end
		else begin
			uart_tx_start <= 0;
			rd_pulse <= 0;
			case (rstate)
				3'd0: begin
					rd_timeout <= 0;
					if (read_req_flag) begin
						r_idx <= 0;
						rstate <= 3'd1;
					end
				end
				3'd1:
					if (!ddr3_busy) begin
						rd_pulse <= 1;
						rd_timeout <= 0;
						rstate <= 3'd2;
					end
					else if (rd_timeout >= 8'd100) begin
						rd_timeout <= 0;
						rstate <= 3'd7;
					end
					else
						rd_timeout <= rd_timeout + 1;
				3'd2:
					if (ddr3_busy) begin
						rd_timeout <= 0;
						rstate <= 3'd3;
					end
					else if (rd_timeout >= 8'd100) begin
						rd_timeout <= 0;
						rstate <= 3'd7;
					end
					else
						rd_timeout <= rd_timeout + 1;
				3'd3:
					if (ddr3_data_ready) begin
						rd_timeout <= 0;
						r_buffer[r_idx] <= ddr3_dout;
						if (r_idx == 31) begin
							r_idx <= 0;
							tx_nibble_idx <= 0;
							rstate <= 3'd4;
						end
						else begin
							r_idx <= r_idx + 1;
							rstate <= 3'd1;
						end
					end
					else if (rd_timeout >= 8'd100) begin
						rd_timeout <= 0;
						r_buffer[r_idx] <= 16'hdead;
						if (r_idx == 31) begin
							r_idx <= 0;
							tx_nibble_idx <= 0;
							rstate <= 3'd4;
						end
						else begin
							r_idx <= r_idx + 1;
							rstate <= 3'd1;
						end
					end
					else
						rd_timeout <= rd_timeout + 1;
				3'd7: begin
					r_buffer[r_idx] <= 16'hffff;
					if (r_idx == 31) begin
						r_idx <= 0;
						tx_nibble_idx <= 0;
						rstate <= 3'd4;
					end
					else begin
						r_idx <= r_idx + 1;
						rstate <= 3'd1;
					end
				end
				3'd4: begin
					uart_tx_start <= 1;
					if (tx_nibble_idx < 4)
						uart_tx_data <= nipu_pkg_hex2ascii(r_buffer[r_idx][(3 - tx_nibble_idx) * 4+:4]);
					else if (tx_nibble_idx == 4)
						uart_tx_data <= 8'h0d;
					else
						uart_tx_data <= 8'h0a;
					rstate <= 3'd5;
				end
				3'd5: begin
					uart_tx_start <= 0;
					if (uart_tx_busy) begin
						rd_timeout <= 0;
						rstate <= 3'd6;
					end
					else if (rd_timeout >= 8'd100) begin
						rd_timeout <= 0;
						rstate <= 3'd6;
					end
					else
						rd_timeout <= rd_timeout + 1;
				end
				3'd6:
					if (!uart_tx_busy) begin
						if (tx_nibble_idx == 5) begin
							tx_nibble_idx <= 0;
							if (r_idx == 31)
								rstate <= 3'd0;
							else begin
								r_idx <= r_idx + 1;
								rstate <= 3'd4;
							end
						end
						else begin
							tx_nibble_idx <= tx_nibble_idx + 1;
							rstate <= 3'd4;
						end
					end
			endcase
		end
	uart_tx #(
		.CLK_FREQ(100000000),
		.BAUD_RATE(115200)
	) u_tx(
		.clk(clk_100m),
		.rst_n(sys_rst_n),
		.tx_start(uart_tx_start),
		.tx_data(uart_tx_data),
		.tx_pin(uart_tx_out),
		.tx_busy(uart_tx_busy)
	);
endmodule
module dma (
	clk_100m,
	sys_rst_n,
	start,
	src_addr,
	done,
	ddr3_wr,
	ddr3_rd,
	ddr3_addr,
	ddr3_din,
	ddr3_dout,
	ddr3_data_ready,
	ddr3_busy,
	net_we,
	net_sel,
	net_addr,
	net_wdata,
	net_c_mem,
	net_start,
	net_done
);
	input wire clk_100m;
	input wire sys_rst_n;
	input wire start;
	input wire [26:0] src_addr;
	output reg done;
	output reg ddr3_wr;
	output reg ddr3_rd;
	output reg [26:0] ddr3_addr;
	output reg [15:0] ddr3_din;
	input wire [15:0] ddr3_dout;
	input wire ddr3_data_ready;
	input wire ddr3_busy;
	output reg net_we;
	output reg net_sel;
	output reg [3:0] net_addr;
	output reg [15:0] net_wdata;
	input wire [511:0] net_c_mem;
	output reg net_start;
	input wire net_done;
	reg [3:0] state;
	reg [5:0] idx;
	reg [15:0] read_buffer [0:31];
	always @(posedge clk_100m or negedge sys_rst_n)
		if (!sys_rst_n) begin
			state <= 4'd0;
			ddr3_rd <= 0;
			ddr3_wr <= 0;
			net_we <= 0;
			net_sel <= 0;
			net_start <= 0;
			idx <= 0;
			done <= 0;
			ddr3_addr <= 0;
			ddr3_din <= 0;
		end
		else begin
			ddr3_rd <= 0;
			ddr3_wr <= 0;
			net_we <= 0;
			net_start <= 0;
			ddr3_din <= 16'd0;
			case (state)
				4'd0: begin
					done <= 0;
					if (start) begin
						idx <= 0;
						state <= 4'd1;
					end
				end
				4'd1:
					if (!ddr3_busy) begin
						ddr3_addr <= src_addr + idx;
						ddr3_rd <= 1;
						state <= 4'd2;
					end
				4'd2:
					if (ddr3_data_ready) begin
						read_buffer[idx] <= ddr3_dout;
						if (idx == 31)
							state <= 4'd3;
						else begin
							idx <= idx + 1;
							state <= 4'd1;
						end
					end
				4'd3:
					if (idx < 32) begin
						net_we <= 1;
						net_sel <= (idx < 16 ? 1'b0 : 1'b1);
						net_addr <= (idx < 16 ? idx[3:0] : idx - 6'd16);
						net_wdata <= read_buffer[idx];
						idx <= idx + 1;
					end
					else begin
						net_we <= 0;
						idx <= 0;
						state <= 4'd4;
					end
				4'd4: begin
					net_start <= 1;
					state <= 4'd5;
				end
				4'd5:
					if (net_done) begin
						idx <= 0;
						state <= 4'd6;
					end
				4'd6:
					if (!ddr3_busy) begin
						ddr3_addr <= (src_addr + 32) + idx;
						ddr3_din <= net_c_mem[idx * 16+:16];
						ddr3_wr <= 1;
						state <= 4'd6;
						if (idx == 31)
							state <= 4'd7;
						else
							idx <= idx + 1;
					end
				4'd7: begin
					done <= 1;
					state <= 4'd0;
				end
				default: state <= 4'd0;
			endcase
		end
endmodule
module network (
	clk,
	rst_n,
	cfg,
	host_we,
	host_sel,
	host_addr,
	host_wdata,
	start,
	c_mem,
	done
);
	parameter [0:0] USE_FLOAT = 1'b0;
	input wire clk;
	input wire rst_n;
	input wire [15:0] cfg;
	input wire host_we;
	input wire host_sel;
	input wire [3:0] host_addr;
	input wire [15:0] host_wdata;
	input wire start;
	output wire [511:0] c_mem;
	output wire done;
	reg [15:0] a_mem [0:15];
	reg [15:0] b_mem [0:15];
	reg [31:0] c_reg [0:15];
	always @(posedge clk)
		if (host_we) begin
			if (!host_sel)
				a_mem[host_addr] <= host_wdata;
			else
				b_mem[host_addr] <= host_wdata;
		end
	reg [1:0] row;
	reg load_comp;
	wire comp_valid;
	wire comp_done;
	wire signed [15:0] comp_val;
	wire [1:0] comp_idx;
	compressor4 comp(
		.clk(clk),
		.rst_n(rst_n),
		.load(load_comp),
		.v0(a_mem[(row * 4) + 0]),
		.v1(a_mem[(row * 4) + 1]),
		.v2(a_mem[(row * 4) + 2]),
		.v3(a_mem[(row * 4) + 3]),
		.out_val(comp_val),
		.out_idx(comp_idx),
		.out_valid(comp_valid),
		.done(comp_done)
	);
	reg clear_mac;
	wire signed [31:0] mac_acc [0:3];
	genvar _gv_pj_1;
	generate
		for (_gv_pj_1 = 0; _gv_pj_1 < 4; _gv_pj_1 = _gv_pj_1 + 1) begin : MAC_COL
			localparam pj = _gv_pj_1;
			mac #(.USE_FLOAT(USE_FLOAT)) m(
				.clk(clk),
				.rst_n(rst_n),
				.clear(clear_mac),
				.cfg(cfg),
				.a_val(comp_val),
				.a_idx(comp_idx),
				.a_valid(comp_valid),
				.b0(b_mem[0 + pj]),
				.b1(b_mem[4 + pj]),
				.b2(b_mem[8 + pj]),
				.b3(b_mem[12 + pj]),
				.acc(mac_acc[pj])
			);
		end
	endgenerate
	genvar _gv_g_1;
	generate
		for (_gv_g_1 = 0; _gv_g_1 < 16; _gv_g_1 = _gv_g_1 + 1) begin : C_PACK
			localparam g = _gv_g_1;
			assign c_mem[g * 32+:32] = c_reg[g];
		end
	endgenerate
	reg [2:0] state;
	always @(posedge clk or negedge rst_n)
		if (!rst_n) begin
			state <= 3'd0;
			row <= 0;
			load_comp <= 0;
			clear_mac <= 1;
		end
		else
			case (state)
				3'd0:
					if (start) begin
						row <= 0;
						load_comp <= 1;
						clear_mac <= 1;
						state <= 3'd1;
					end
				3'd1: begin
					load_comp <= 0;
					clear_mac <= 0;
					state <= 3'd2;
				end
				3'd2:
					if (comp_done)
						state <= 3'd3;
				3'd3: begin
					c_reg[(row * 4) + 0] <= mac_acc[0];
					c_reg[(row * 4) + 1] <= mac_acc[1];
					c_reg[(row * 4) + 2] <= mac_acc[2];
					c_reg[(row * 4) + 3] <= mac_acc[3];
					if (row == 2'd3)
						state <= 3'd4;
					else begin
						row <= row + 2'd1;
						load_comp <= 1;
						clear_mac <= 1;
						state <= 3'd1;
					end
				end
				3'd4: state <= 3'd0;
				default: state <= 3'd0;
			endcase
	assign done = state == 3'd4;
endmodule
module mac (
	clk,
	rst_n,
	clear,
	cfg,
	a_val,
	a_idx,
	a_valid,
	b0,
	b1,
	b2,
	b3,
	acc
);
	reg _sv2v_0;
	parameter [0:0] USE_FLOAT = 1'b0;
	input wire clk;
	input wire rst_n;
	input wire clear;
	input wire [15:0] cfg;
	input wire signed [15:0] a_val;
	input wire [1:0] a_idx;
	input wire a_valid;
	input wire signed [15:0] b0;
	input wire signed [15:0] b1;
	input wire signed [15:0] b2;
	input wire signed [15:0] b3;
	output reg signed [31:0] acc;
	reg signed [15:0] selected_b;
	always @(*) begin
		if (_sv2v_0)
			;
		case (a_idx)
			2'd0: selected_b = b0;
			2'd1: selected_b = b1;
			2'd2: selected_b = b2;
			2'd3: selected_b = b3;
		endcase
	end
	reg [4:0] int_width = {1'b0, cfg[4:1]};
	wire [3:0] exp_w = cfg[8:5];
	wire [3:0] mant_w = cfg[12:9];
	wire has_inf = cfg[13];
	wire signed [31:0] int_mac_res;
	wire signed [31:0] mac_res_muxed;
	int_mac imac(
		.clk(clk),
		.int_width(int_width),
		.a(a_val),
		.b(selected_b),
		.c(acc),
		.result(int_mac_res)
	);
	generate
		if (USE_FLOAT) begin : g_fp
			wire signed [15:0] float_mac_res;
			float_mac fmac(
				.clk(clk),
				.exp_w(exp_w),
				.mant_w(mant_w),
				.has_inf(has_inf),
				.a(a_val),
				.b(selected_b),
				.c(acc[15:0]),
				.result(float_mac_res)
			);
			wire is_float = cfg[0];
			assign mac_res_muxed = (is_float ? {{16 {float_mac_res[15]}}, float_mac_res} : int_mac_res);
		end
		else begin : g_int
			assign mac_res_muxed = int_mac_res;
		end
	endgenerate
	always @(posedge clk or negedge rst_n)
		if (!rst_n)
			acc <= 0;
		else if (clear)
			acc <= 0;
		else if (a_valid)
			acc <= mac_res_muxed;
	initial _sv2v_0 = 0;
endmodule
module int_mac (
	clk,
	int_width,
	a,
	b,
	c,
	result
);
	input wire clk;
	input wire [4:0] int_width;
	input wire signed [15:0] a;
	input wire signed [15:0] b;
	input wire signed [31:0] c;
	output wire signed [31:0] result;
	wire [15:0] mask;
	wire [15:0] sign_mask_a;
	wire [15:0] sign_mask_b;
	wire [15:0] a_eff;
	wire [15:0] b_eff;
	wire sbit_a;
	wire sbit_b;
	assign mask = (16'd1 << int_width) - 16'd1;
	assign sbit_a = a[int_width - 1];
	assign sbit_b = b[int_width - 1];
	assign sign_mask_a = ~mask & {16 {sbit_a}};
	assign sign_mask_b = ~mask & {16 {sbit_b}};
	assign a_eff = (a & mask) | sign_mask_a;
	assign b_eff = (b & mask) | sign_mask_b;
	wire signed [31:0] a_32;
	wire signed [31:0] b_32;
	wire signed [31:0] prod;
	assign a_32 = {{16 {a_eff[15]}}, a_eff};
	assign b_32 = {{16 {b_eff[15]}}, b_eff};
	assign prod = a_32 * b_32;
	wire signed [32:0] sum;
	assign sum = prod + c;
	assign result = sum[31:0];
endmodule
module float_decode (
	in,
	exp_w,
	mant_w,
	has_inf,
	sign,
	exp,
	mant,
	is_zero,
	is_nan,
	is_inf
);
	reg _sv2v_0;
	input wire [15:0] in;
	input wire [3:0] exp_w;
	input wire [3:0] mant_w;
	input wire has_inf;
	output wire sign;
	output reg signed [9:0] exp;
	output reg [7:0] mant;
	output reg is_zero;
	output reg is_nan;
	output reg is_inf;
	wire [7:0] exp_max = (8'd1 << exp_w) - 8'd1;
	wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
	wire [7:0] bias = (exp_max - 8'd1) >> 1;
	wire signed [9:0] SE = 10'sd1 - $signed({2'b00, bias});
	wire [15:0] shifted = in >> mant_w;
	wire [7:0] exp_field = shifted[7:0] & exp_max;
	wire [7:0] mant_field = in[7:0] & mant_max;
	wire sign_bit = in[exp_w + mant_w];
	wire [7:0] mant_shifted = mant_field << (7 - mant_w);
	assign sign = sign_bit;
	always @(*) begin
		if (_sv2v_0)
			;
		exp = 10'sd0;
		mant = 8'd0;
		is_zero = 0;
		is_nan = 0;
		is_inf = 0;
		if (exp_field == exp_max) begin
			if (has_inf) begin
				if (mant_field == 8'd0)
					is_inf = 1'b1;
				else
					is_nan = 1'b1;
			end
			else if (mant_field == mant_max)
				is_nan = 1'b1;
			else begin
				exp = $signed({2'b00, exp_field}) - $signed({2'b00, bias});
				mant = {1'b1, mant_shifted[6:0]};
			end
		end
		else if (exp_field == 8'd0) begin
			if (mant_field == 8'd0)
				is_zero = 1'b1;
			else begin
				exp = SE;
				mant = {1'b0, mant_shifted[6:0]};
			end
		end
		else begin
			exp = $signed({2'b00, exp_field}) - $signed({2'b00, bias});
			mant = {1'b1, mant_shifted[6:0]};
		end
	end
	initial _sv2v_0 = 0;
endmodule
module float_mac (
	clk,
	exp_w,
	mant_w,
	has_inf,
	a,
	b,
	c,
	result
);
	reg _sv2v_0;
	input wire clk;
	input wire [3:0] exp_w;
	input wire [3:0] mant_w;
	input wire has_inf;
	input wire [15:0] a;
	input wire [15:0] b;
	input wire [15:0] c;
	output wire [15:0] result;
	wire [7:0] exp_max = (8'd1 << exp_w) - 8'd1;
	wire [7:0] mant_max = (8'd1 << mant_w) - 8'd1;
	wire [7:0] bias = (exp_max - 8'd1) >> 1;
	wire a_sign;
	wire b_sign;
	wire c_sign;
	wire signed [9:0] a_exp;
	wire signed [9:0] b_exp;
	wire signed [9:0] c_exp;
	wire [7:0] a_mant;
	wire [7:0] b_mant;
	wire [7:0] c_mant;
	wire a_zero;
	wire b_zero;
	wire c_zero;
	wire a_nan;
	wire b_nan;
	wire c_nan;
	wire a_inf;
	wire b_inf;
	wire c_inf;
	float_decode da(
		.in(a),
		.exp_w(exp_w),
		.mant_w(mant_w),
		.has_inf(has_inf),
		.sign(a_sign),
		.exp(a_exp),
		.mant(a_mant),
		.is_zero(a_zero),
		.is_nan(a_nan),
		.is_inf(a_inf)
	);
	float_decode db(
		.in(b),
		.exp_w(exp_w),
		.mant_w(mant_w),
		.has_inf(has_inf),
		.sign(b_sign),
		.exp(b_exp),
		.mant(b_mant),
		.is_zero(b_zero),
		.is_nan(b_nan),
		.is_inf(b_inf)
	);
	float_decode dc(
		.in(c),
		.exp_w(exp_w),
		.mant_w(mant_w),
		.has_inf(has_inf),
		.sign(c_sign),
		.exp(c_exp),
		.mant(c_mant),
		.is_zero(c_zero),
		.is_nan(c_nan),
		.is_inf(c_inf)
	);
	wire a_sub = (((a_mant[7] == 1'b0) && !a_zero) && !a_nan) && !a_inf;
	wire b_sub = (((b_mant[7] == 1'b0) && !b_zero) && !b_nan) && !b_inf;
	wire a_eff_zero = a_zero | a_sub;
	wire b_eff_zero = b_zero | b_sub;
	wire prod_sign = a_sign ^ b_sign;
	wire signed [10:0] prod_exp_raw = a_exp + b_exp;
	wire [15:0] prod_mant_full = a_mant * b_mant;
	wire prod_shift = prod_mant_full[15];
	wire prod_nan = ((a_nan | b_nan) | (a_inf & b_eff_zero)) | (b_inf & a_eff_zero);
	wire prod_inf = (a_inf | b_inf) & ~prod_nan;
	wire prod_zero = ((a_eff_zero | b_eff_zero) & ~prod_nan) & ~prod_inf;
	wire [7:0] prod_mant = ((prod_zero | prod_nan) | prod_inf ? 8'd0 : (prod_shift ? prod_mant_full[15:8] : prod_mant_full[14:7]));
	wire signed [10:0] prod_exp = ((prod_zero | prod_nan) | prod_inf ? 11'sd0 : prod_exp_raw + (prod_shift ? 11'sd1 : 11'sd0));
	wire c_sub = (((c_mant[7] == 1'b0) && !c_zero) && !c_nan) && !c_inf;
	wire c_eff_zero = c_zero | c_sub;
	wire signed [10:0] max_exp = (prod_exp > c_exp ? prod_exp : c_exp);
	wire signed [10:0] shift_p_raw = max_exp - prod_exp;
	wire signed [10:0] shift_c_raw = max_exp - c_exp;
	wire p_negligible = shift_p_raw > 11'sd20;
	wire c_negligible = shift_c_raw > 11'sd20;
	wire [4:0] shift_p_cap = (p_negligible ? 5'd20 : shift_p_raw[4:0]);
	wire [4:0] shift_c_cap = (c_negligible ? 5'd20 : shift_c_raw[4:0]);
	wire signed [31:0] signed_p_mant = (prod_sign ? -$signed({24'd0, prod_mant}) : $signed({24'd0, prod_mant}));
	wire signed [31:0] signed_c_mant = (c_sign ? -$signed({24'd0, c_mant}) : $signed({24'd0, c_mant}));
	wire signed [31:0] signed_p_aligned = (p_negligible ? 32'sd0 : signed_p_mant >>> shift_p_cap);
	wire signed [31:0] signed_c_aligned = (c_negligible ? 32'sd0 : signed_c_mant >>> shift_c_cap);
	wire signed [32:0] signed_sum = {signed_p_aligned[31], signed_p_aligned} + {signed_c_aligned[31], signed_c_aligned};
	wire sum_sign_raw = signed_sum[32];
	wire [32:0] sum_mag_raw = (sum_sign_raw ? -signed_sum : signed_sum);
	reg [5:0] lead_pos;
	always @(*) begin
		if (_sv2v_0)
			;
		lead_pos = 6'd0;
		begin : sv2v_autoblock_1
			reg signed [31:0] k;
			for (k = 0; k <= 32; k = k + 1)
				if (sum_mag_raw[k])
					lead_pos = k[5:0];
		end
	end
	wire signed [6:0] norm_shift = $signed({1'b0, lead_pos}) - 7'sd7;
	reg [32:0] sum_shifted;
	reg ovf;
	reg [33:0] rounded;
	always @(*) begin
		if (_sv2v_0)
			;
		rounded = {1'b0, sum_mag_raw};
		sum_shifted = sum_mag_raw;
		ovf = 1'b0;
		if (norm_shift > 7'sd0) begin
			rounded = {1'b0, sum_mag_raw} + {1'b0, 33'd1 << (norm_shift - 1)};
			sum_shifted = rounded[32:0] >> norm_shift;
			ovf = sum_shifted[8];
			if (ovf)
				sum_shifted = sum_shifted >> 1;
		end
		else if (norm_shift < 7'sd0)
			sum_shifted = sum_mag_raw << -norm_shift;
	end
	wire [7:0] sum_mant_norm = sum_shifted[7:0];
	wire signed [10:0] exp_wide = (max_exp + {{4 {norm_shift[6]}}, norm_shift}) + (ovf ? 11'sd1 : 11'sd0);
	reg signed [10:0] exp_final;
	always @(*) begin
		if (_sv2v_0)
			;
		if (exp_wide > 11'sd511)
			exp_final = 11'sd511;
		else if (exp_wide < -11'sd512)
			exp_final = -11'sd512;
		else
			exp_final = exp_wide;
	end
	wire sum_is_zero = sum_mag_raw == 33'd0;
	wire base_nan = (prod_nan | c_nan) | ((prod_inf & c_inf) & (prod_sign != c_sign));
	wire base_inf = (prod_inf | c_inf) & ~base_nan;
	wire base_zero = ((prod_zero & c_eff_zero) & ~base_nan) & ~base_inf;
	wire align_zero = ((~base_nan & ~base_inf) & ~base_zero) & sum_is_zero;
	wire sum_nan = base_nan;
	wire sum_inf = base_inf;
	wire sum_zero = base_zero | align_zero;
	reg sum_sign;
	reg signed [10:0] sum_exp;
	reg [7:0] sum_mant;
	always @(*) begin
		if (_sv2v_0)
			;
		sum_sign = 1'b0;
		sum_exp = 11'sd0;
		sum_mant = 8'd0;
		if (base_nan)
			;
		else if (base_inf)
			sum_sign = (prod_inf ? prod_sign : c_sign);
		else if (base_zero | align_zero)
			;
		else if (prod_zero) begin
			sum_sign = c_sign;
			sum_exp = c_exp;
			sum_mant = c_mant;
		end
		else if (c_eff_zero) begin
			sum_sign = prod_sign;
			sum_exp = prod_exp;
			sum_mant = prod_mant;
		end
		else begin
			sum_sign = sum_sign_raw;
			sum_exp = exp_final;
			sum_mant = sum_mant_norm;
		end
	end
	wire [3:0] enc_shift = 4'd7 - mant_w;
	wire [8:0] round_bias = (enc_shift > 4'd0 ? 9'd1 << (enc_shift - 4'd1) : 9'd0);
	wire [8:0] rounded_enc = {1'b0, sum_mant} + round_bias;
	wire [8:0] shifted = rounded_enc >> enc_shift;
	wire enc_ovf = (shifted >> (mant_w + 4'd1)) & 1'b1;
	wire [7:0] mant_field = shifted[7:0] & mant_max;
	wire signed [10:0] biased_exp = (sum_exp + {3'b000, bias}) + (enc_ovf ? 11'sd1 : 11'sd0);
	wire exp_ovf = (has_inf ? biased_exp >= $signed({3'b000, exp_max}) : biased_exp > $signed({3'b000, exp_max}));
	wire exp_unf = biased_exp < 11'sd1;
	reg [15:0] encoded;
	always @(*) begin
		if (_sv2v_0)
			;
		encoded = 16'd0;
		if (sum_nan) begin
			encoded = ({8'd0, exp_max} << mant_w) | {8'd0, mant_max};
			encoded[exp_w + mant_w] = 1'b0;
		end
		else if (sum_zero)
			encoded = 16'd0;
		else if (sum_inf || exp_ovf) begin
			if (has_inf) begin
				encoded = {8'd0, exp_max} << mant_w;
				encoded[exp_w + mant_w] = sum_sign;
			end
			else begin
				encoded = ({8'd0, exp_max} << mant_w) | {8'd0, mant_max - 8'd1};
				encoded[exp_w + mant_w] = sum_sign;
			end
		end
		else if (exp_unf)
			encoded = 16'd0;
		else if ((!has_inf && (biased_exp == $signed({3'b000, exp_max}))) && (mant_field == mant_max)) begin
			encoded = ({8'd0, exp_max} << mant_w) | {8'd0, mant_max - 8'd1};
			encoded[exp_w + mant_w] = sum_sign;
		end
		else begin
			encoded = ({8'd0, biased_exp[7:0]} << mant_w) | {8'd0, mant_field};
			encoded[exp_w + mant_w] = sum_sign;
		end
	end
	assign result = encoded;
	initial _sv2v_0 = 0;
endmodule
module compressor4 (
	clk,
	rst_n,
	load,
	v0,
	v1,
	v2,
	v3,
	out_val,
	out_idx,
	out_valid,
	done
);
	reg _sv2v_0;
	input wire clk;
	input wire rst_n;
	input wire load;
	input wire signed [15:0] v0;
	input wire signed [15:0] v1;
	input wire signed [15:0] v2;
	input wire signed [15:0] v3;
	output reg signed [15:0] out_val;
	output reg [1:0] out_idx;
	output reg out_valid;
	output wire done;
	reg signed [15:0] val_held [0:3];
	reg [3:0] pending;
	reg active;
	always @(posedge clk)
		if (load) begin
			val_held[0] <= v0;
			val_held[1] <= v1;
			val_held[2] <= v2;
			val_held[3] <= v3;
		end
	always @(posedge clk or negedge rst_n)
		if (!rst_n) begin
			pending <= 4'd0;
			active <= 1'b0;
		end
		else if (load) begin
			pending <= {v3 != 32'sd0, v2 != 32'sd0, v1 != 32'sd0, v0 != 32'sd0};
			active <= 1'b1;
		end
		else if (active && (pending == 4'd0))
			active <= 1'b0;
		else if (active && out_valid)
			pending[out_idx] <= 1'b0;
	always @(*) begin
		if (_sv2v_0)
			;
		out_valid = 1'b0;
		out_idx = 2'd0;
		out_val = 16'sd0;
		if (pending[0]) begin
			out_valid = 1;
			out_idx = 0;
			out_val = val_held[0];
		end
		else if (pending[1]) begin
			out_valid = 1;
			out_idx = 1;
			out_val = val_held[1];
		end
		else if (pending[2]) begin
			out_valid = 1;
			out_idx = 2;
			out_val = val_held[2];
		end
		else if (pending[3]) begin
			out_valid = 1;
			out_idx = 3;
			out_val = val_held[3];
		end
	end
	assign done = !active;
	initial _sv2v_0 = 0;
endmodule
module uart_rx (
	clk,
	rst_n,
	rx_pin,
	rx_data,
	rx_valid
);
	parameter integer CLK_FREQ = 27000000;
	parameter integer BAUD_RATE = 115200;
	input wire clk;
	input wire rst_n;
	input wire rx_pin;
	output reg [7:0] rx_data;
	output reg rx_valid;
	localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;
	localparam integer HALF = DIVISOR / 2;
	reg [1:0] state;
	reg [15:0] clk_cnt;
	reg [3:0] bit_idx;
	reg [7:0] shift;
	always @(posedge clk or negedge rst_n)
		if (!rst_n) begin
			state <= 2'd0;
			clk_cnt <= 0;
			bit_idx <= 0;
			shift <= 0;
			rx_data <= 0;
			rx_valid <= 0;
		end
		else begin
			rx_valid <= 1'b0;
			case (state)
				2'd0: begin
					clk_cnt <= 0;
					bit_idx <= 0;
					if (rx_pin == 1'b0)
						state <= 2'd1;
				end
				2'd1:
					if (clk_cnt == (HALF - 1)) begin
						clk_cnt <= 0;
						if (rx_pin == 1'b0)
							state <= 2'd2;
						else
							state <= 2'd0;
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
				2'd2:
					if (clk_cnt == (DIVISOR - 1)) begin
						clk_cnt <= 0;
						shift[bit_idx] <= rx_pin;
						if (bit_idx == 4'd7)
							state <= 2'd3;
						else
							bit_idx <= bit_idx + 4'd1;
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
				2'd3:
					if (clk_cnt == (DIVISOR - 1)) begin
						clk_cnt <= 0;
						rx_data <= shift;
						rx_valid <= 1'b1;
						state <= 2'd0;
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
			endcase
		end
endmodule
module uart_tx (
	clk,
	rst_n,
	tx_start,
	tx_data,
	tx_pin,
	tx_busy
);
	parameter integer CLK_FREQ = 27000000;
	parameter integer BAUD_RATE = 115200;
	input wire clk;
	input wire rst_n;
	input wire tx_start;
	input wire [7:0] tx_data;
	output reg tx_pin;
	output reg tx_busy;
	localparam integer DIVISOR = CLK_FREQ / BAUD_RATE;
	reg [1:0] state;
	reg [15:0] clk_cnt;
	reg [2:0] bit_idx;
	reg [7:0] data_reg;
	always @(posedge clk or negedge rst_n)
		if (!rst_n) begin
			state <= 2'd0;
			clk_cnt <= 0;
			bit_idx <= 0;
			data_reg <= 0;
			tx_pin <= 1'b1;
			tx_busy <= 1'b0;
		end
		else
			case (state)
				2'd0: begin
					tx_pin <= 1'b1;
					tx_busy <= 1'b0;
					clk_cnt <= 0;
					bit_idx <= 0;
					if (tx_start) begin
						data_reg <= tx_data;
						tx_pin <= 1'b0;
						tx_busy <= 1'b1;
						state <= 2'd1;
					end
				end
				2'd1:
					if (clk_cnt == (DIVISOR - 1)) begin
						clk_cnt <= 0;
						bit_idx <= 0;
						tx_pin <= data_reg[0];
						state <= 2'd2;
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
				2'd2:
					if (clk_cnt == (DIVISOR - 1)) begin
						clk_cnt <= 0;
						if (bit_idx == 3'd7) begin
							tx_pin <= 1'b1;
							state <= 2'd3;
						end
						else begin
							bit_idx <= bit_idx + 3'd1;
							tx_pin <= data_reg[bit_idx + 3'd1];
						end
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
				2'd3:
					if (clk_cnt == (DIVISOR - 1)) begin
						clk_cnt <= 0;
						tx_pin <= 1'b1;
						tx_busy <= 1'b0;
						state <= 2'd0;
					end
					else
						clk_cnt <= clk_cnt + 16'd1;
			endcase
endmodule
