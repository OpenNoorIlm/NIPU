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
module ddr3_controller (
	DDR3_DQ,
	DDR3_DQS,
	DDR3_A,
	DDR3_BA,
	DDR3_nRAS,
	DDR3_nCAS,
	DDR3_nWE,
	DDR3_nCS,
	DDR3_CK,
	DDR3_CKE,
	DDR3_nRESET,
	DDR3_DM,
	DDR3_ODT,
	pclk,
	fclk,
	ck,
	resetn,
	rd,
	wr,
	refresh,
	addr,
	din,
	dout,
	dout128,
	data_ready,
	busy,
	write_level_done,
	wstep,
	read_calib_done,
	rclkpos,
	rclksel,
	debug
);
	parameter ROW_WIDTH = 13;
	parameter COL_WIDTH = 10;
	parameter BANK_WIDTH = 3;
	parameter CAS = 6;
	parameter BL = 2;
	parameter CWL = 5;
	parameter WR = 6;
	parameter MRD = 8;
	parameter RP = 6;
	parameter RCD = 6;
	parameter RC = 20;
	parameter MOD = 12;
	inout [15:0] DDR3_DQ;
	inout [1:0] DDR3_DQS;
	output wire [ROW_WIDTH - 1:0] DDR3_A;
	output wire [BANK_WIDTH - 1:0] DDR3_BA;
	output wire DDR3_nRAS;
	output wire DDR3_nCAS;
	output wire DDR3_nWE;
	output wire DDR3_nCS;
	output wire DDR3_CK;
	output reg DDR3_CKE;
	output wire DDR3_nRESET;
	output wire [1:0] DDR3_DM;
	output wire DDR3_ODT;
	input pclk;
	input fclk;
	input ck;
	input resetn;
	input rd;
	input wr;
	input refresh;
	input [((BANK_WIDTH + ROW_WIDTH) + COL_WIDTH) - 1:0] addr;
	input [15:0] din;
	output wire [15:0] dout;
	output wire [127:0] dout128;
	output reg data_ready = 1'b0;
	output reg busy = 1'b1;
	output wire write_level_done;
	output reg [7:0] wstep;
	output wire read_calib_done;
	output reg [1:0] rclkpos;
	output reg [2:0] rclksel;
	output wire [63:0] debug;
	localparam WLMRD = 44;
	localparam SERDES = 16;
	localparam USEC = 100;
	wire dlllock;
	wire rst_lock_n = resetn & dlllock;
	reg resetn_delay;
	assign DDR3_nRESET = rst_lock_n & resetn_delay;
	assign DDR3_ODT = 1'b1;
	reg [15:0] dq_out [7:0];
	reg [0:3] dq_oen;
	wire [15:0] dq_in [7:0];
	reg [0:7] dqs_out;
	reg [0:3] dqs_oen;
	reg [0:7] dm_out;
	reg [7:0] cnt_read = 0;
	reg [7:0] cnt_write = 0;
	reg [3:0] state;
	function automatic [7:0] sv2v_cast_8;
		input reg [7:0] inp;
		sv2v_cast_8 = inp;
	endfunction
	assign debug = {cnt_write, cnt_read, sv2v_cast_8(state)};
	reg nRAS [3:0];
	reg nCAS [3:0];
	reg nWE [3:0];
	reg [ROW_WIDTH - 1:0] A [3:0];
	reg [2:0] BA [3:0];
	assign DDR3_CK = ck;
	assign DDR3_nCS = 1'b0;
	assign dout128 = {dq_in[0], dq_in[1], dq_in[2], dq_in[3], dq_in[4], dq_in[5], dq_in[6], dq_in[7]};
	assign dout = dq_in[0];
	localparam RST_WAIT = 4'd0;
	localparam CKE_WAIT = 4'b0001;
	localparam CONFIG = 4'd2;
	localparam ZQCL = 4'd3;
	localparam IDLE = 4'd4;
	localparam READ = 4'd5;
	localparam WRITE = 4'd6;
	localparam REFRESH = 4'd7;
	localparam WRITE_LEVELING = 4'd8;
	localparam READ_CALIB = 4'd9;
	reg [4:0] cycle;
	reg tick;
	reg [16:0] tick_counter = 17'd50000;
	localparam CMD_SetModeReg = 3'b000;
	localparam CMD_AutoRefresh = 3'b001;
	localparam CMD_PreCharge = 3'b010;
	localparam CMD_BankActivate = 3'b011;
	localparam CMD_Write = 3'b100;
	localparam CMD_Read = 3'b101;
	localparam CMD_ZQCL = 3'b110;
	localparam CMD_NOP = 3'b111;
	localparam [1:0] M_BL = 2'b01;
	localparam [3:0] M_CAS = 4'b0100;
	localparam [2:0] M_CWL = 3'b000;
	localparam [2:0] M_WR = 3'b010;
	localparam M_DLLReset = 1'b1;
	localparam M_RTT_NOM = 3'b000;
	localparam M_RTT_WR = 2'b01;
	localparam M_RTT_WR_off = 2'b00;
	localparam M_DRIVE = 2'b00;
	localparam M_AL = 2'b00;
	wire [15:0] MR0 = {4'b0000, M_WR, M_DLLReset, 1'b0, M_CAS[3:1], 1'b0, M_CAS[0], M_BL};
	wire [15:0] MR1 = {6'b001000, M_RTT_NOM[2], 2'b00, M_RTT_NOM[1], M_DRIVE[1], M_AL, M_RTT_NOM[0], M_DRIVE[0], 1'b0};
	wire [15:0] MR2 = {5'b01000, M_RTT_WR_off, 3'b000, M_CWL, 3'b000};
	wire [15:0] MR2_RTT_WR = {5'b01000, M_RTT_WR, 3'b000, M_CWL, 3'b000};
	wire [15:0] MR3 = 16'b0110000000000000;
	reg wlevel_done = 1'b0;
	reg [3:0] wlevel_cnt = 3'b000;
	assign write_level_done = wlevel_done;
	reg [3:0] dqs_read = 4'b0000;
	reg dqs_hold = 1'b0;
	wire [1:0] rburst;
	reg [1:0] rburst_seen;
	reg rcalib_done = 1'b0;
	reg [3:0] rcalib_cnt = 4'b0000;
	assign read_calib_done = rcalib_done;
	localparam WLEVEL_COUNT = 1;
	localparam RCALIB_COUNT = 8;
	function automatic [4:0] sv2v_cast_5;
		input reg [4:0] inp;
		sv2v_cast_5 = inp;
	endfunction
	always @(posedge pclk)
		if (rst_lock_n) begin
			cycle <= (cycle == 5'd31 ? 5'd31 : cycle + 4'd1);
			tick <= tick_counter == 16'd1;
			tick_counter <= (tick_counter == 0 ? 0 : tick_counter - 16'd1);
			{nRAS[0], nCAS[0], nWE[0]} <= CMD_NOP;
			{nRAS[1], nCAS[1], nWE[1]} <= CMD_NOP;
			{nRAS[2], nCAS[2], nWE[2]} <= CMD_NOP;
			{nRAS[3], nCAS[3], nWE[3]} <= CMD_NOP;
			A[0] <= 1'b0;
			A[1] <= 1'b0;
			A[2] <= 1'b0;
			A[3] <= 1'b0;
			BA[0] <= 3'b000;
			BA[1] <= 3'b000;
			BA[2] <= 3'b000;
			BA[3] <= 3'b000;
			dm_out = 8'b11111111;
			dqs_oen[0:3] <= 4'b1111;
			dq_oen[0:3] <= 4'b1111;
			dqs_hold <= 1'b0;
			casex ({state, cycle})
				{RST_WAIT, 5'bxxxxx}:
					if (tick) begin
						resetn_delay <= 1'b1;
						tick_counter <= 50020;
						state <= CKE_WAIT;
					end
				{CKE_WAIT, 5'bxxxxx}: begin
					if (tick_counter == 16'd15)
						DDR3_CKE <= 1'b1;
					if (tick) begin
						state <= CONFIG;
						cycle <= 0;
					end
				end
				{CONFIG, 5'd0}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR2;
				end
				{CONFIG, sv2v_cast_5(MRD / 4)}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR3;
				end
				{CONFIG, sv2v_cast_5(MRD / 2)}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR1;
				end
				{CONFIG, sv2v_cast_5((MRD * 3) / 4)}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR0;
				end
				{CONFIG, sv2v_cast_5((((MRD * 3) / 4) + (MOD / 4)) + 1)}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_ZQCL;
					A[0][10] <= 1'b1;
					tick_counter <= 16'd512 + 2;
					state <= ZQCL;
				end
				{ZQCL, 5'bxxxxx}:
					if (tick) begin
						state <= WRITE_LEVELING;
						cycle <= 0;
					end
				{IDLE, 5'bxxxxx}:
					if (rd | wr) begin
						{nRAS[0], nCAS[0], nWE[0]} <= CMD_BankActivate;
						BA[0] <= addr[((ROW_WIDTH + COL_WIDTH) + BANK_WIDTH) - 1:ROW_WIDTH + COL_WIDTH];
						A[0] <= addr[(ROW_WIDTH + COL_WIDTH) - 1:COL_WIDTH];
						state <= (rd ? READ : WRITE);
						if (rd)
							cnt_read <= (cnt_read == 8'hff ? 8'hff : cnt_read + 1);
						if (wr)
							cnt_write <= (cnt_write == 8'hff ? 8'hff : cnt_write + 1);
						cycle <= 4'd1;
						busy <= 1'b1;
						if (rd)
							dqs_hold <= 1'b1;
					end
					else if (refresh) begin
						{nRAS[0], nCAS[0], nWE[0]} <= CMD_AutoRefresh;
						state <= REFRESH;
						cycle <= 4'd1;
						busy <= 1'b1;
					end
				{READ, sv2v_cast_5(RCD / 4)}: begin
					{nRAS[RCD % 4], nCAS[RCD % 4], nWE[RCD % 4]} <= CMD_Read;
					BA[RCD % 4] <= addr[((ROW_WIDTH + COL_WIDTH) + BANK_WIDTH) - 1:ROW_WIDTH + COL_WIDTH];
					A[RCD % 4][12] <= 1'b1;
					A[RCD % 4][10] <= 1'b1;
					A[RCD % 4][9:0] <= addr[COL_WIDTH - 1:0];
					dqs_hold <= 1'b1;
				end
				{READ, sv2v_cast_5((((RCD + CAS) + SERDES) / 4) + 1)}: data_ready <= 1'b1;
				{READ, sv2v_cast_5((((RCD + CAS) + SERDES) / 4) + 2)}: begin
					data_ready <= 1'b0;
					busy <= 0;
					state <= IDLE;
				end
				{WRITE, sv2v_cast_5(RCD / 4)}: begin
					{nRAS[RCD % 4], nCAS[RCD % 4], nWE[RCD % 4]} <= CMD_Write;
					BA[RCD % 4] <= addr[((ROW_WIDTH + COL_WIDTH) + BANK_WIDTH) - 1:ROW_WIDTH + COL_WIDTH];
					A[RCD % 4][10] <= 1'b1;
					A[RCD % 4][9:0] <= addr[COL_WIDTH - 1:0];
					A[RCD % 4][12] <= 1'b0;
				end
				{WRITE, sv2v_cast_5((RCD + CWL) / 4)}: begin
					dqs_out <= 8'b11111110;
					dqs_oen <= 4'b1110;
					dq_out[6] <= 0;
					dq_out[7] <= din;
					dq_out[4] <= 0;
					dq_out[5] <= 0;
					dq_oen <= 4'b1110;
					dm_out[7] <= addr[1:0] != 2'b00;
				end
				{WRITE, sv2v_cast_5(((RCD + CWL) / 4) + 1)}: begin
					dqs_out <= 8'b10100000;
					dqs_oen <= 4'b0011;
					dq_out[0] <= din;
					dq_out[1] <= din;
					dq_out[2] <= din;
					dq_out[3] <= 0;
					dq_oen <= 4'b0011;
					dm_out[0] <= addr[1:0] != 2'b01;
					dm_out[1] <= addr[1:0] != 2'b10;
					dm_out[2] <= addr[1:0] != 2'b11;
				end
				{WRITE, 5'd5}: begin
					busy <= 0;
					state <= IDLE;
				end
				{REFRESH, sv2v_cast_5(RC / 4)}: begin
					state <= IDLE;
					busy <= 0;
				end
				{WRITE_LEVELING, 5'd0}: begin
					$display("Entering WRITE LEVELING");
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR1 | 8'b10000100;
					wlevel_cnt <= 0;
				end
				{WRITE_LEVELING, 5'd10}, {WRITE_LEVELING, 5'd12}, {WRITE_LEVELING, 5'd13}, {WRITE_LEVELING, 5'd14}, {WRITE_LEVELING, 5'd15}, {WRITE_LEVELING, 5'd16}: begin
					dqs_out[0:7] <= 8'b00000000;
					dqs_oen[0:3] <= 4'b0000;
				end
				{WRITE_LEVELING, 5'd11}: begin
					$display("wstep=%d", wstep);
					dqs_out[0:7] <= 8'b10101010;
					dqs_oen[0:3] <= 4'b0000;
				end
				{WRITE_LEVELING, 5'd17}: begin
					dqs_out[0:7] <= 8'b00000000;
					dqs_oen[0:3] <= 4'b0000;
					if (~DDR3_DQ[0] || ~DDR3_DQ[8]) begin
						wstep <= wstep + 1'd1;
						wlevel_cnt <= 0;
						cycle <= 5'd10;
					end
					else begin
						wlevel_cnt <= wlevel_cnt + 1'b1;
						if (wlevel_cnt == 4'd0) begin
							$display("Write leveling process finished.");
							wlevel_done <= 1'b1;
							{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
							{BA[0], A[0][12:0]} <= MR1;
						end
						else
							cycle <= 5'd10;
					end
				end
				{WRITE_LEVELING, sv2v_cast_5(((WLMRD + MRD) / 4) + 6)}: begin
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_SetModeReg;
					{BA[0], A[0][12:0]} <= MR2_RTT_WR;
				end
				{WRITE_LEVELING, sv2v_cast_5((((WLMRD + MRD) + MOD) / 4) + 6)}: begin
					state <= READ_CALIB;
					cycle <= 0;
				end
				{READ_CALIB, 5'd0}: begin
					$display("Entering READ CALIBRATION");
					{nRAS[0], nCAS[0], nWE[0]} <= CMD_BankActivate;
					BA[0] <= 0;
					A[0] <= 0;
					rcalib_cnt <= 0;
				end
				{READ_CALIB, sv2v_cast_5(RCD / 4)}: begin
					$display("rclkpos=%d, rclksel=%d", rclkpos, rclksel);
					{nRAS[2], nCAS[2], nWE[2]} <= CMD_Read;
					A[2][12] <= 1'b1;
					A[2][10] <= 1'b0;
					A[2][9:0] <= 0;
				end
				{READ_CALIB, sv2v_cast_5((RCD / 4) + 10)}:
					if (rburst_seen != 2'b11) begin
						rclksel <= rclksel + 3'b001;
						rclkpos <= (rclksel == 3'd7 ? rclkpos + 2'b01 : rclkpos);
						rcalib_cnt <= 0;
						cycle <= sv2v_cast_5(RCD / 4);
					end
					else begin
						rcalib_cnt <= rcalib_cnt + 1'b1;
						if (rcalib_cnt == 4'd7) begin
							rcalib_done <= 1'b1;
							{nRAS[0], nCAS[0], nWE[0]} <= CMD_PreCharge;
							BA[0] <= 0;
							A[0] <= 0;
						end
						else
							cycle <= sv2v_cast_5(RCD / 4);
					end
				{READ_CALIB, sv2v_cast_5(((RCD / 4) + 10) + (RP / 4))}: begin
					$display("All initialization DONE...");
					busy <= 1'b0;
					state <= IDLE;
				end
			endcase
		end
		else if (~rst_lock_n) begin
			busy <= 1'b1;
			data_ready <= 1'b0;
			DDR3_CKE <= 1'b0;
			{nRAS[0], nCAS[0], nWE[0]} <= CMD_NOP;
			{nRAS[1], nCAS[1], nWE[1]} <= CMD_NOP;
			{nRAS[2], nCAS[2], nWE[2]} <= CMD_NOP;
			{nRAS[3], nCAS[3], nWE[3]} <= CMD_NOP;
			tick_counter <= 16'd60000;
			tick <= 0;
			cycle <= 0;
			wlevel_cnt <= 0;
			wlevel_done <= 2'b00;
			wstep <= 0;
			rcalib_cnt <= 0;
			rcalib_done <= 0;
			rclkpos <= 0;
			rclksel <= 0;
			resetn_delay <= 1'b0;
			state <= RST_WAIT;
		end
	always @(posedge pclk) begin
		if (rburst[0])
			rburst_seen[0] <= 1'b1;
		if (rburst[1])
			rburst_seen[1] <= 1'b1;
		if ({state, cycle} == {READ_CALIB, sv2v_cast_5(RCD / 4)})
			rburst_seen <= 2'b00;
		if (~rst_lock_n)
			rburst_seen <= 2'b00;
	end
	always @(posedge pclk) begin
		dqs_read <= 0;
		if (((state == READ) || (state == READ_CALIB)) && (cycle == sv2v_cast_5((rclkpos + (RCD / 4)) + 1)))
			dqs_read <= 4'b1111;
	end
	wire [7:0] dllstep;
	DLL #(
		.SCAL_EN("true"),
		.CODESCAL("101")
	) dll(
		.CLKIN(fclk),
		.RESET(~resetn),
		.STOP(0),
		.UPDNCNTL(1'b0),
		.STEP(dllstep),
		.LOCK(dlllock)
	);
	wire [2:0] dqs_waddr [1:0];
	wire [2:0] dqs_raddr [1:0];
	wire clk_dqsr [1:0];
	wire clk_dqsw [1:0];
	wire clk_dqsw270 [1:0];
	genvar _gv_i0_1;
	generate
		for (_gv_i0_1 = 0; _gv_i0_1 < 2; _gv_i0_1 = _gv_i0_1 + 1) begin : gen_dqs_controller
			localparam i0 = _gv_i0_1;
			DQS #(
				.DQS_MODE("X4"),
				.HWL("false")
			) u_dqs(
				.FCLK(fclk),
				.PCLK(pclk),
				.DQSIN(DDR3_DQS[i0]),
				.RESET(~rst_lock_n),
				.HOLD(dqs_hold),
				.RLOADN(1'b0),
				.WLOADN(1'b0),
				.RMOVE(1'b0),
				.WMOVE(1'b0),
				.DLLSTEP(dllstep),
				.WSTEP(wstep),
				.RCLKSEL(rclksel),
				.READ(dqs_read),
				.DQSR90(clk_dqsr[i0]),
				.WPOINT(dqs_waddr[i0]),
				.RPOINT(dqs_raddr[i0]),
				.DQSW0(clk_dqsw[i0]),
				.DQSW270(clk_dqsw270[i0]),
				.RBURST(rburst[i0])
			);
		end
	endgenerate
	wire [15:0] dq_buf;
	wire [15:0] dq_buf_oen;
	genvar _gv_i1_1;
	generate
		for (_gv_i1_1 = 0; _gv_i1_1 < 16; _gv_i1_1 = _gv_i1_1 + 1) begin : gen_dq
			localparam i1 = _gv_i1_1;
			OSER8_MEM #(.TCLK_SOURCE("DQSW270")) oser_dq(
				.D0(dq_out[0][i1]),
				.D1(dq_out[1][i1]),
				.D2(dq_out[2][i1]),
				.D3(dq_out[3][i1]),
				.D4(dq_out[4][i1]),
				.D5(dq_out[5][i1]),
				.D6(dq_out[6][i1]),
				.D7(dq_out[7][i1]),
				.TX0(dq_oen[0]),
				.TX1(dq_oen[1]),
				.TX2(dq_oen[2]),
				.TX3(dq_oen[3]),
				.FCLK(fclk),
				.PCLK(pclk),
				.TCLK(clk_dqsw270[i1 / 8]),
				.RESET(~rst_lock_n || ~dlllock),
				.Q0(dq_buf[i1]),
				.Q1(dq_buf_oen[i1])
			);
			assign DDR3_DQ[i1] = (dq_buf_oen[i1] ? 1'bz : dq_buf[i1]);
			IDES8_MEM iser_dq(
				.D(DDR3_DQ[i1]),
				.ICLK(clk_dqsr[i1 / 8]),
				.FCLK(fclk),
				.PCLK(pclk),
				.CALIB(1'b0),
				.RESET(~rst_lock_n),
				.Q0(dq_in[0][i1]),
				.Q1(dq_in[1][i1]),
				.Q2(dq_in[2][i1]),
				.Q3(dq_in[3][i1]),
				.Q4(dq_in[4][i1]),
				.Q5(dq_in[5][i1]),
				.Q6(dq_in[6][i1]),
				.Q7(dq_in[7][i1]),
				.WADDR(dqs_waddr[i1 / 8]),
				.RADDR(dqs_raddr[i1 / 8])
			);
		end
	endgenerate
	wire [1:0] dqs_buf;
	wire [1:0] dqs_buf_oen;
	wire [1:0] dqs_buf_delayed;
	genvar _gv_i2_1;
	generate
		for (_gv_i2_1 = 0; _gv_i2_1 < 2; _gv_i2_1 = _gv_i2_1 + 1) begin : gen_dqs
			localparam i2 = _gv_i2_1;
			OSER8_MEM oser_dqs(
				.D0(dqs_out[0]),
				.D1(dqs_out[1]),
				.D2(dqs_out[2]),
				.D3(dqs_out[3]),
				.D4(dqs_out[4]),
				.D5(dqs_out[5]),
				.D6(dqs_out[6]),
				.D7(dqs_out[7]),
				.TX0(dqs_oen[0]),
				.TX1(dqs_oen[1]),
				.TX2(dqs_oen[2]),
				.TX3(dqs_oen[3]),
				.FCLK(fclk),
				.PCLK(pclk),
				.TCLK(clk_dqsw[i2]),
				.RESET(~rst_lock_n),
				.Q0(dqs_buf[i2]),
				.Q1(dqs_buf_oen[i2])
			);
			assign DDR3_DQS[i2] = (dqs_buf_oen[i2] ? 1'bz : dqs_buf[i2]);
			OSER8_MEM #(.TCLK_SOURCE("DQSW270")) oser_dm(
				.D0(dm_out[0]),
				.D1(dm_out[1]),
				.D2(dm_out[2]),
				.D3(dm_out[3]),
				.D4(dm_out[4]),
				.D5(dm_out[5]),
				.D6(dm_out[6]),
				.D7(dm_out[7]),
				.FCLK(fclk),
				.PCLK(pclk),
				.TCLK(clk_dqsw270[i2]),
				.RESET(~rst_lock_n),
				.Q0(DDR3_DM[i2])
			);
		end
	endgenerate
	OSER8 oser_nras(
		.D0(nRAS[0]),
		.D1(nRAS[0]),
		.D2(nRAS[1]),
		.D3(nRAS[1]),
		.D4(nRAS[2]),
		.D5(nRAS[2]),
		.D6(nRAS[3]),
		.D7(nRAS[3]),
		.FCLK(fclk),
		.PCLK(pclk),
		.RESET(~rst_lock_n),
		.Q0(DDR3_nRAS)
	);
	OSER8 oser_ncas(
		.D0(nCAS[0]),
		.D1(nCAS[0]),
		.D2(nCAS[1]),
		.D3(nCAS[1]),
		.D4(nCAS[2]),
		.D5(nCAS[2]),
		.D6(nCAS[3]),
		.D7(nCAS[3]),
		.FCLK(fclk),
		.PCLK(pclk),
		.RESET(~rst_lock_n),
		.Q0(DDR3_nCAS)
	);
	OSER8 oser_nwe(
		.D0(nWE[0]),
		.D1(nWE[0]),
		.D2(nWE[1]),
		.D3(nWE[1]),
		.D4(nWE[2]),
		.D5(nWE[2]),
		.D6(nWE[3]),
		.D7(nWE[3]),
		.FCLK(fclk),
		.PCLK(pclk),
		.RESET(~rst_lock_n),
		.Q0(DDR3_nWE)
	);
	genvar _gv_i3_1;
	generate
		for (_gv_i3_1 = 0; _gv_i3_1 < ROW_WIDTH; _gv_i3_1 = _gv_i3_1 + 1) begin : gen_a
			localparam i3 = _gv_i3_1;
			OSER8 oser_a(
				.D0(A[0][i3]),
				.D1(A[0][i3]),
				.D2(A[1][i3]),
				.D3(A[1][i3]),
				.D4(A[2][i3]),
				.D5(A[2][i3]),
				.D6(A[3][i3]),
				.D7(A[3][i3]),
				.FCLK(fclk),
				.PCLK(pclk),
				.RESET(~rst_lock_n),
				.Q0(DDR3_A[i3])
			);
		end
	endgenerate
	genvar _gv_i4_1;
	generate
		for (_gv_i4_1 = 0; _gv_i4_1 < 3; _gv_i4_1 = _gv_i4_1 + 1) begin : gen_ba
			localparam i4 = _gv_i4_1;
			OSER8 oser_ba(
				.D0(BA[0][i4]),
				.D1(BA[0][i4]),
				.D2(BA[1][i4]),
				.D3(BA[1][i4]),
				.D4(BA[2][i4]),
				.D5(BA[2][i4]),
				.D6(BA[3][i4]),
				.D7(BA[3][i4]),
				.FCLK(fclk),
				.PCLK(pclk),
				.RESET(~rst_lock_n),
				.Q0(DDR3_BA[i4])
			);
		end
	endgenerate
endmodule
module Gowin_rPLL (
	clkout,
	clkoutp,
	lock,
	clkoutd,
	clkin
);
	output wire clkout;
	output wire clkoutp;
	output wire lock;
	output wire clkoutd;
	input clkin;
	wire clkoutd3_o;
	wire gw_gnd;
	assign gw_gnd = 1'b0;
	rPLL rpll_inst(
		.CLKOUT(clkout),
		.LOCK(lock),
		.CLKOUTP(clkoutp),
		.CLKOUTD(clkoutd),
		.CLKOUTD3(clkoutd3_o),
		.RESET(gw_gnd),
		.RESET_P(gw_gnd),
		.CLKIN(clkin),
		.CLKFB(gw_gnd),
		.FBDSEL({gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd}),
		.IDSEL({gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd}),
		.ODSEL({gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd, gw_gnd}),
		.PSDA({gw_gnd, gw_gnd, gw_gnd, gw_gnd}),
		.DUTYDA({gw_gnd, gw_gnd, gw_gnd, gw_gnd}),
		.FDLY({gw_gnd, gw_gnd, gw_gnd, gw_gnd})
	);
	defparam rpll_inst.FBDIV_SEL = 58;
	defparam rpll_inst.IDIV_SEL = 3;
	defparam rpll_inst.ODIV_SEL = 2;
	defparam rpll_inst.DYN_SDIV_SEL = 4;
	defparam rpll_inst.FCLKIN = "27";
	defparam rpll_inst.DYN_IDIV_SEL = "false";
	defparam rpll_inst.DYN_FBDIV_SEL = "false";
	defparam rpll_inst.DYN_ODIV_SEL = "false";
	defparam rpll_inst.PSDA_SEL = "0100";
	defparam rpll_inst.DYN_DA_EN = "false";
	defparam rpll_inst.DUTYDA_SEL = "1000";
	defparam rpll_inst.CLKOUT_FT_DIR = 1'b1;
	defparam rpll_inst.CLKOUTP_FT_DIR = 1'b1;
	defparam rpll_inst.CLKOUT_DLY_STEP = 0;
	defparam rpll_inst.CLKOUTP_DLY_STEP = 0;
	defparam rpll_inst.CLKFB_SEL = "internal";
	defparam rpll_inst.CLKOUT_BYPASS = "false";
	defparam rpll_inst.CLKOUTP_BYPASS = "false";
	defparam rpll_inst.CLKOUTD_BYPASS = "false";
	defparam rpll_inst.CLKOUTD_SRC = "CLKOUT";
	defparam rpll_inst.CLKOUTD3_SRC = "CLKOUT";
	defparam rpll_inst.DEVICE = "GW2A-18C";
endmodule
// Missing Gowin primitives for Yosys
module OSER8_MEM (
    input D0, D1, D2, D3, D4, D5, D6, D7,
    input TX0, TX1, TX2, TX3,
    input FCLK, PCLK, TCLK, RESET,
    output Q0, Q1
);
    parameter TCLK_SOURCE = "DQSW270";
endmodule

module IDES8_MEM (
    input D, ICLK, FCLK, PCLK, CALIB, RESET,
    output Q0, Q1, Q2, Q3, Q4, Q5, Q6, Q7,
    input [2:0] WADDR, RADDR
);
endmodule

module DLL (
    input CLKIN, RESET, STOP, UPDNCNTL,
    output [7:0] STEP,
    output LOCK
);
    parameter SCAL_EN = "true";
    parameter CODESCAL = "101";
endmodule

module DQS (
    input FCLK, PCLK, DQSIN, RESET, HOLD, RLOADN, WLOADN, RMOVE, WMOVE,
    input [7:0] DLLSTEP, WSTEP, 
    input [2:0] RCLKSEL,
    input [3:0] READ,
    output DQSR90, 
    output [2:0] WPOINT, RPOINT,
    output DQSW0, DQSW270,
    output RBURST
);
    parameter DQS_MODE = "X4";
    parameter HWL = "false";
endmodule
