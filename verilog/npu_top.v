// npu_top.v - Top-level NPU with 8x8 systolic array, AXI4-Lite control, and AXI-Stream DMA
module npu_top (
    input wire clk,
    input wire rst_n,

    input wire [11:0] s_axi_awaddr,
    input wire s_axi_awvalid,
    output wire s_axi_awready,
    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,
    output wire [1:0] s_axi_bresp,
    output wire s_axi_bvalid,
    input wire s_axi_bready,
    input wire [11:0] s_axi_araddr,
    input wire s_axi_arvalid,
    output wire s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0] s_axi_rresp,
    output wire s_axi_rvalid,
    input wire s_axi_rready,

    input wire [31:0] s_axis_tdata,
    input wire [3:0] s_axis_tkeep,
    input wire s_axis_tvalid,
    output wire s_axis_tready,
    input wire s_axis_tlast,

    output reg [31:0] m_axis_tdata,
    output wire [3:0] m_axis_tkeep,
    output reg m_axis_tvalid,
    input wire m_axis_tready,
    output reg m_axis_tlast
);

assign s_axi_bresp = 2'b00;
assign s_axi_rresp = 2'b00;
assign m_axis_tkeep = 4'b1111;

// Split reset fanout across subsystems to meet 100 MHz setup timing
(* equivalent_register_removal = "no" *) (* DONT_TOUCH = "yes" *) reg rst_n_ctrl;
(* equivalent_register_removal = "no" *) (* DONT_TOUCH = "yes" *) reg rst_n_sys;
(* equivalent_register_removal = "no" *) (* DONT_TOUCH = "yes" *) reg rst_n_abuf;

always @(posedge clk) begin
    rst_n_ctrl <= rst_n;
    rst_n_sys <= rst_n;
    rst_n_abuf <= rst_n;
end

wire axi_npu_start;
reg dma_auto_start;
wire eff_npu_start = axi_npu_start | dma_auto_start;
reg npu_busy;
reg ctrl_done_d1;

wire [3:0] digit_out;

wire ctrl_addr_start;
wire [1:0] ctrl_layer;
wire ctrl_buf_sel;
wire ctrl_done;
wire ctrl_done_rise = ctrl_done && !ctrl_done_d1;

wire axi_img_wr_en;
wire [10:0] axi_img_wr_addr;
wire [7:0] axi_img_wr_data;

wire [5:0] axi_pe_mon_addr;
wire [31:0] axi_pe_mon_acc;
wire array_active;
wire [63:0] pe_active_mask;

reg [10:0] dma_rx_addr;
reg tx_active;
assign s_axis_tready = !npu_busy && !tx_active;
wire dma_rx_hs = s_axis_tvalid && s_axis_tready;
wire dma_rx_wr_en = dma_rx_hs && (s_axis_tkeep != 4'b0000);
wire [2:0] dma_rx_bytes = {2'b00, s_axis_tkeep[0]} + {2'b00, s_axis_tkeep[1]} +
                          {2'b00, s_axis_tkeep[2]} + {2'b00, s_axis_tkeep[3]};

reg signed [31:0] tx_logits [0:9];
reg [31:0] tx_pkt [0:12];
reg [3:0] tx_logit_idx;
reg [3:0] tx_idx;

// Stage 0 -> Stage 1 alignment for 1-cycle memory read latency
wire s0_valid;
wire mac_en_s0;
wire acc_clear_s0;
wire dot_last_s0;
wire h_shift_pad_s0;
wire [7:0] lane_valid_s0;
wire [10:0] weight_addr_s0;
wire [10:0] act_rd_addr_s0;
wire pool_dh_s0;
wire [3:0] ph_s0;
wire [3:0] pw_base_s0;
wire [7:0] wr_mask_s0;
wire oc_grp_s0;
wire [3:0] oc_lin_s0;
wire [15:0] mult_m_s0;
wire logit_valid_s0;
wire layer_done;

reg s1_valid;
reg mac_en_s1;
reg acc_clear_s1;
reg dot_last_s1;
reg h_shift_pad_s1;
reg [7:0] lane_valid_s1;
reg pool_dh_s1;
reg [3:0] ph_s1;
reg [3:0] pw_base_s1;
reg [7:0] wr_mask_s1;
reg oc_grp_s1;
reg [3:0] oc_lin_s1;
reg [15:0] mult_m_s1;
reg [1:0] layer_s1;
reg logit_valid_s1;

reg tile_pool_dh;
reg [3:0] tile_ph;
reg [3:0] tile_pw_base;
reg [7:0] tile_wr_mask;
reg tile_oc_grp;
reg [3:0] tile_oc_lin;
reg [15:0] tile_mult_m;
reg [1:0] tile_layer;

wire [63:0] weight_data;
wire [63:0] act_rd_data;

reg signed [63:0] a_in_aligned;
wire signed [63:0] b_in_aligned = weight_data;
wire sys_res_valid;
wire signed [2047:0] sys_res_out;
wire signed [2047:0] sys_pe_live;

assign axi_pe_mon_acc = sys_pe_live[(axi_pe_mon_addr * 32) +: 32];
assign array_active = ^sys_pe_live;

reg s2_tile_done;
reg wr_en_s3;
reg [10:0] wr_addr_s3;
reg [7:0] wr_mask_s3;
reg [63:0] wr_data_s3;

reg argmax_in_valid;
reg signed [31:0] argmax_logit;

axi4_lite_slave u_axi (
    .clk(clk),
    .rst_n(rst_n),
    .s_axi_awaddr(s_axi_awaddr),
    .s_axi_awvalid(s_axi_awvalid),
    .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata),
    .s_axi_wvalid(s_axi_wvalid),
    .s_axi_wready(s_axi_wready),
    .s_axi_bvalid(s_axi_bvalid),
    .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr),
    .s_axi_arvalid(s_axi_arvalid),
    .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata),
    .s_axi_rvalid(s_axi_rvalid),
    .s_axi_rready(s_axi_rready),
    .npu_start(axi_npu_start),
    .npu_done(ctrl_done && !npu_busy),
    .digit_out(digit_out),
    .img_wr_en(axi_img_wr_en),
    .img_wr_addr(axi_img_wr_addr),
    .img_wr_data(axi_img_wr_data),
    .pe_mon_addr(axi_pe_mon_addr),
    .pe_mon_acc(axi_pe_mon_acc),
    .array_active(array_active),
    .pe_active_mask(pe_active_mask)
);

npu_controller u_ctrl (
    .clk(clk),
    .rst_n(rst_n_ctrl),
    .start(eff_npu_start),
    .addr_done(layer_done),
    .addr_start(ctrl_addr_start),
    .layer(ctrl_layer),
    .buf_sel(ctrl_buf_sel),
    .done(ctrl_done)
);

addr_gen u_addr (
    .clk(clk),
    .rst_n(rst_n_ctrl),
    .start(ctrl_addr_start),
    .layer(ctrl_layer),
    .s2_tile_done(s2_tile_done),
    .s0_valid(s0_valid),
    .mac_en(mac_en_s0),
    .acc_clear(acc_clear_s0),
    .dot_last(dot_last_s0),
    .h_shift_pad(h_shift_pad_s0),
    .lane_valid(lane_valid_s0),
    .weight_addr(weight_addr_s0),
    .act_rd_addr(act_rd_addr_s0),
    .pool_dh(pool_dh_s0),
    .ph_out(ph_s0),
    .pw_base_out(pw_base_s0),
    .wr_mask_out(wr_mask_s0),
    .oc_grp_out(oc_grp_s0),
    .oc_lin_out(oc_lin_s0),
    .mult_m(mult_m_s0),
    .logit_valid(logit_valid_s0),
    .done(layer_done)
);

weight_rom_64 #(
    .DEPTH(1133),
    .MEM_FILE("D:/Projects/EDI-NPU/verilog/weights_64.mem")
) u_wrom (
    .clk(clk),
    .addr(weight_addr_s0),
    .data(weight_data)
);

always @(posedge clk) begin
    if (!rst_n_ctrl) begin
        s1_valid <= 1'b0;
        mac_en_s1 <= 1'b0;
        acc_clear_s1 <= 1'b0;
        dot_last_s1 <= 1'b0;
        h_shift_pad_s1 <= 1'b0;
        lane_valid_s1 <= 8'h00;
        pool_dh_s1 <= 1'b0;
        ph_s1 <= 4'd0;
        pw_base_s1 <= 4'd0;
        wr_mask_s1 <= 8'h00;
        oc_grp_s1 <= 1'b0;
        oc_lin_s1 <= 4'd0;
        mult_m_s1 <= 16'd0;
        layer_s1 <= 2'd0;
        logit_valid_s1 <= 1'b0;

        tile_pool_dh <= 1'b0;
        tile_ph <= 4'd0;
        tile_pw_base <= 4'd0;
        tile_wr_mask <= 8'h00;
        tile_oc_grp <= 1'b0;
        tile_oc_lin <= 4'd0;
        tile_mult_m <= 16'd0;
        tile_layer <= 2'd0;
    end else begin
        s1_valid <= s0_valid;
        mac_en_s1 <= mac_en_s0;
        acc_clear_s1 <= acc_clear_s0;
        dot_last_s1 <= dot_last_s0;
        h_shift_pad_s1 <= h_shift_pad_s0;
        lane_valid_s1 <= lane_valid_s0;
        pool_dh_s1 <= pool_dh_s0;
        ph_s1 <= ph_s0;
        pw_base_s1 <= pw_base_s0;
        wr_mask_s1 <= wr_mask_s0;
        oc_grp_s1 <= oc_grp_s0;
        oc_lin_s1 <= oc_lin_s0;
        mult_m_s1 <= mult_m_s0;
        layer_s1 <= ctrl_layer;
        logit_valid_s1 <= logit_valid_s0;

        if (s1_valid && dot_last_s1) begin
            tile_pool_dh <= pool_dh_s1;
            tile_ph <= ph_s1;
            tile_pw_base <= pw_base_s1;
            tile_wr_mask <= wr_mask_s1;
            tile_oc_grp <= oc_grp_s1;
            tile_oc_lin <= oc_lin_s1;
            tile_mult_m <= mult_m_s1;
            tile_layer <= layer_s1;
        end
    end
end

// Zero out-of-bounds lanes and handle ow_base=0, kw=0 left border shift
integer ln;
always @(*) begin
    a_in_aligned = 64'd0;
    for (ln = 0; ln < 8; ln = ln + 1) begin
        if (!lane_valid_s1[ln]) begin
            a_in_aligned[(ln * 8) +: 8] = 8'sd0;
        end else if (h_shift_pad_s1) begin
            if (ln > 0)
                a_in_aligned[(ln * 8) +: 8] = act_rd_data[((ln - 1) * 8) +: 8];
        end else begin
            a_in_aligned[(ln * 8) +: 8] = act_rd_data[(ln * 8) +: 8];
        end
    end
end

systolic_core u_mac (
    .clk(clk),
    .rst_n(rst_n_sys),
    .acc_clear(acc_clear_s1 & s1_valid),
    .mac_en(mac_en_s1 & s1_valid),
    .dot_last(dot_last_s1 & s1_valid),
    .a_in(a_in_aligned),
    .b_in(b_in_aligned),
    .res_valid(sys_res_valid),
    .res_out(sys_res_out),
    .pe_acc_live(sys_pe_live),
    .pe_active_mask(pe_active_mask)
);

reg signed [31:0] conv_bias [0:7];
reg signed [31:0] lin_bias;

always @(*) begin
    conv_bias[0] = 32'sd0; conv_bias[1] = 32'sd0;
    conv_bias[2] = 32'sd0; conv_bias[3] = 32'sd0;
    conv_bias[4] = 32'sd0; conv_bias[5] = 32'sd0;
    conv_bias[6] = 32'sd0; conv_bias[7] = 32'sd0;

    if (tile_layer == 2'b00) begin
        conv_bias[0] = 32'sd2373;
        conv_bias[1] = -32'sd1979;
        conv_bias[2] = -32'sd112;
        conv_bias[3] = 32'sd15;
        conv_bias[4] = -32'sd57;
        conv_bias[5] = 32'sd1011;
        conv_bias[6] = -32'sd3529;
        conv_bias[7] = 32'sd3595;
    end else if (tile_layer == 2'b01) begin
        if (!tile_oc_grp) begin
            conv_bias[0] = -32'sd1379;
            conv_bias[1] = -32'sd599;
            conv_bias[2] = -32'sd969;
            conv_bias[3] = -32'sd694;
            conv_bias[4] = -32'sd1469;
            conv_bias[5] = -32'sd962;
            conv_bias[6] = 32'sd479;
            conv_bias[7] = -32'sd203;
        end else begin
            conv_bias[0] = -32'sd1506;
            conv_bias[1] = 32'sd300;
            conv_bias[2] = 32'sd407;
            conv_bias[3] = -32'sd1378;
            conv_bias[4] = -32'sd171;
            conv_bias[5] = 32'sd620;
            conv_bias[6] = 32'sd271;
            conv_bias[7] = -32'sd517;
        end
    end
end

always @(*) begin
    case (tile_oc_lin)
        4'd0: lin_bias = 32'sd21;
        4'd1: lin_bias = 32'sd18;
        4'd2: lin_bias = 32'sd12;
        4'd3: lin_bias = -32'sd143;
        4'd4: lin_bias = -32'sd100;
        4'd5: lin_bias = -32'sd18;
        4'd6: lin_bias = 32'sd65;
        4'd7: lin_bias = 32'sd15;
        4'd8: lin_bias = 32'sd7;
        4'd9: lin_bias = 32'sd9;
        default: lin_bias = 32'sd0;
    endcase
end

wire signed [31:0] cap_grid [0:7][0:7];
genvar gr, gc;
generate
    for (gr = 0; gr < 8; gr = gr + 1) begin : g_row
        for (gc = 0; gc < 8; gc = gc + 1) begin : g_col
            assign cap_grid[gr][gc] = sys_res_out[((gr * 8 + gc) * 32) +: 32];
        end
    end
endgenerate

// Stage 2: Bias + ReLU -> DSP48E1 multiply -> round/clip -> 2x2 MaxPool
localparam S2_IDLE = 3'd0;
localparam S2_CONV_DRAIN = 3'd1;
localparam S2_CONV_WRITE = 3'd2;
localparam S2_WR_FLUSH = 3'd3;
localparam S2_LIN_SUM = 3'd4;
localparam S2_LIN_FINAL = 3'd5;

reg [2:0] s2_state;
reg [3:0] s2_step;
reg [2:0] s2_wr_ch;
reg signed [31:0] lin_sum_lo, lin_sum_hi;

// 3-stage registered requantizer splits DSP multiply from 48-bit rounding carry chain
reg s2a_valid;
reg [2:0] s2a_row;
reg signed [31:0] relu_reg [0:7];

reg s2m_valid;
reg [2:0] s2m_row;
(* use_dsp = "yes" *) reg signed [47:0] scaled_reg [0:7];

reg s2b_valid;
reg [2:0] s2b_row;
reg [7:0] quant_reg [0:7];

wire signed [47:0] rounded_lane [0:7];
wire signed [31:0] shifted_lane [0:7];

generate
    for (gc = 0; gc < 8; gc = gc + 1) begin : req_lanes
        assign rounded_lane[gc] = scaled_reg[gc] + 48'sd524288;
        assign shifted_lane[gc] = rounded_lane[gc] >>> 20;
    end
endgenerate

reg [7:0] pool_max [0:3][0:7];

integer ci, ki;
reg signed [31:0] tmp_sum;

always @(posedge clk) begin
    if (!rst_n_ctrl) begin
        s2_state <= S2_IDLE;
        s2_step <= 4'd0;
        s2_wr_ch <= 3'd0;
        s2_tile_done <= 1'b0;
        s2a_valid <= 1'b0;
        s2a_row <= 3'd0;
        s2m_valid <= 1'b0;
        s2m_row <= 3'd0;
        s2b_valid <= 1'b0;
        s2b_row <= 3'd0;
        wr_en_s3 <= 1'b0;
        wr_addr_s3 <= 11'd0;
        wr_mask_s3 <= 8'h00;
        wr_data_s3 <= 64'd0;
        argmax_in_valid <= 1'b0;
        argmax_logit <= 32'sd0;
        lin_sum_lo <= 32'sd0;
        lin_sum_hi <= 32'sd0;
        for (ci = 0; ci < 8; ci = ci + 1) begin
            relu_reg[ci] <= 32'sd0;
            scaled_reg[ci] <= 48'sd0;
            quant_reg[ci] <= 8'd0;
            for (ki = 0; ki < 4; ki = ki + 1)
                pool_max[ki][ci] <= 8'd0;
        end
    end else begin
        s2_tile_done <= 1'b0;
        s2a_valid <= 1'b0;
        wr_en_s3 <= 1'b0;
        argmax_in_valid <= 1'b0;

        s2m_valid <= s2a_valid;
        s2m_row <= s2a_row;
        if (s2a_valid) begin
            for (ci = 0; ci < 8; ci = ci + 1) begin
                scaled_reg[ci] <= relu_reg[ci] * $signed({1'b0, tile_mult_m});
            end
        end

        s2b_valid <= s2m_valid;
        s2b_row <= s2m_row;
        if (s2m_valid) begin
            for (ci = 0; ci < 8; ci = ci + 1) begin
                if (shifted_lane[ci] > 32'sd127)
                    quant_reg[ci] <= 8'd127;
                else if (shifted_lane[ci] < 32'sd0)
                    quant_reg[ci] <= 8'd0;
                else
                    quant_reg[ci] <= shifted_lane[ci][7:0];
            end
        end

        if (s2b_valid) begin
            for (ci = 0; ci < 8; ci = ci + 1) begin
                if (!tile_pool_dh && !s2b_row[0]) begin
                    pool_max[s2b_row[2:1]][ci] <= quant_reg[ci];
                end else if (quant_reg[ci] > pool_max[s2b_row[2:1]][ci]) begin
                    pool_max[s2b_row[2:1]][ci] <= quant_reg[ci];
                end
            end
        end

        case (s2_state)
            S2_IDLE: begin
                s2_step <= 4'd0;
                s2_wr_ch <= 3'd0;
                if (sys_res_valid) begin
                    if (tile_layer == 2'b10)
                        s2_state <= S2_LIN_SUM;
                    else
                        s2_state <= S2_CONV_DRAIN;
                end
            end

            S2_CONV_DRAIN: begin
                if (s2_step < 4'd8) begin
                    s2a_valid <= 1'b1;
                    s2a_row <= s2_step[2:0];
                    for (ci = 0; ci < 8; ci = ci + 1) begin
                        tmp_sum = cap_grid[s2_step[2:0]][ci] + conv_bias[ci];
                        relu_reg[ci] <= tmp_sum[31] ? 32'sd0 : tmp_sum;
                    end
                end

                // Wait until step 10 so row 7 finishes 3-stage requant + pool update
                if (s2_step == 4'd10) begin
                    if (tile_pool_dh) begin
                        s2_wr_ch <= 3'd0;
                        s2_state <= S2_CONV_WRITE;
                    end else begin
                        s2_tile_done <= 1'b1;
                        s2_state <= S2_IDLE;
                    end
                end else begin
                    s2_step <= s2_step + 1'b1;
                end
            end

            S2_CONV_WRITE: begin
                wr_en_s3 <= 1'b1;
                wr_mask_s3 <= tile_wr_mask;
                wr_data_s3 <= {32'd0,
                               pool_max[3][s2_wr_ch],
                               pool_max[2][s2_wr_ch],
                               pool_max[1][s2_wr_ch],
                               pool_max[0][s2_wr_ch]};

                if (tile_layer == 2'b00) begin
                    wr_addr_s3 <= ({8'd0, s2_wr_ch} * 11'd196) +
                                  ({7'd0, tile_ph} * 11'd14) +
                                  {7'd0, tile_pw_base};
                end else begin
                    wr_addr_s3 <= ({7'd0, tile_oc_grp, s2_wr_ch} * 11'd49) +
                                  ({7'd0, tile_ph} * 11'd7) +
                                  {7'd0, tile_pw_base};
                end

                if (s2_wr_ch == 3'd7) begin
                    s2_state <= S2_WR_FLUSH;
                end else begin
                    s2_wr_ch <= s2_wr_ch + 1'b1;
                end
            end

            S2_WR_FLUSH: begin
                // 1 cycle for SRAM write to commit before next tile starts reading
                s2_tile_done <= 1'b1;
                s2_state <= S2_IDLE;
            end

            S2_LIN_SUM: begin
                // Split 8-input 32-bit reduction into two cycles for 100 MHz timing
                lin_sum_lo <= (cap_grid[0][0] + cap_grid[1][1]) +
                              (cap_grid[2][2] + cap_grid[3][3]);
                lin_sum_hi <= (cap_grid[4][4] + cap_grid[5][5]) +
                              (cap_grid[6][6] + cap_grid[7][7]) + lin_bias;
                s2_state <= S2_LIN_FINAL;
            end

            S2_LIN_FINAL: begin
                argmax_in_valid <= 1'b1;
                argmax_logit <= lin_sum_lo + lin_sum_hi;
                s2_tile_done <= 1'b1;
                s2_state <= S2_IDLE;
            end

            default: s2_state <= S2_IDLE;
        endcase
    end
end

// AXI4-Stream DMA RX (MM2S -> Bank A) and TX (logits + digit + PE mask -> S2MM)
integer ti;
always @(posedge clk) begin
    if (!rst_n_ctrl) begin
        dma_rx_addr <= 11'd0;
        dma_auto_start <= 1'b0;
        npu_busy <= 1'b0;
        ctrl_done_d1 <= 1'b0;
        tx_logit_idx <= 4'd0;
        tx_active <= 1'b0;
        tx_idx <= 4'd0;
        m_axis_tvalid <= 1'b0;
        m_axis_tdata <= 32'd0;
        m_axis_tlast <= 1'b0;
        for (ti = 0; ti < 10; ti = ti + 1) tx_logits[ti] <= 32'sd0;
        for (ti = 0; ti < 13; ti = ti + 1) tx_pkt[ti] <= 32'd0;
    end else begin
        dma_auto_start <= 1'b0;
        ctrl_done_d1 <= ctrl_done;

        if (axi_npu_start || (dma_rx_hs && s_axis_tlast)) begin
            npu_busy <= 1'b1;
            tx_logit_idx <= 4'd0;
        end else if (ctrl_done_rise) begin
            npu_busy <= 1'b0;
        end

        if (axi_img_wr_en) begin
            dma_rx_addr <= 11'd0;
        end else if (dma_rx_hs) begin
            if (s_axis_tlast) begin
                dma_rx_addr <= 11'd0;
                dma_auto_start <= 1'b1;
            end else begin
                dma_rx_addr <= dma_rx_addr + {8'd0, dma_rx_bytes};
            end
        end

        if (argmax_in_valid && (tx_logit_idx < 4'd10)) begin
            tx_logits[tx_logit_idx] <= argmax_logit;
            tx_logit_idx <= tx_logit_idx + 1'b1;
        end

        if (ctrl_done_rise) begin
            for (ti = 0; ti < 10; ti = ti + 1)
                tx_pkt[ti] <= tx_logits[ti];
            tx_pkt[10] <= {28'd0, digit_out};
            tx_pkt[11] <= pe_active_mask[31:0];
            tx_pkt[12] <= pe_active_mask[63:32];
            tx_active <= 1'b1;
            tx_idx <= 4'd0;
            m_axis_tvalid <= 1'b1;
            m_axis_tdata <= tx_logits[0];
            m_axis_tlast <= 1'b0;
        end else if (tx_active && m_axis_tvalid && m_axis_tready) begin
            if (tx_idx == 4'd12) begin
                tx_active <= 1'b0;
                m_axis_tvalid <= 1'b0;
                m_axis_tlast <= 1'b0;
                tx_idx <= 4'd0;
            end else begin
                tx_idx <= tx_idx + 1'b1;
                m_axis_tdata <= tx_pkt[tx_idx + 4'd1];
                m_axis_tlast <= (tx_idx == 4'd11);
            end
        end
    end
end

wire host_wr_en = axi_img_wr_en || dma_rx_wr_en;
wire buf_sel_mux = host_wr_en ? 1'b1 : ctrl_buf_sel;
wire wr_en_mux = host_wr_en ? 1'b1 : wr_en_s3;
wire [10:0] wr_addr_mux = axi_img_wr_en ? axi_img_wr_addr :
                          dma_rx_wr_en  ? dma_rx_addr     : wr_addr_s3;
wire [7:0] wr_mask_mux = axi_img_wr_en ? 8'b0000_0001 :
                         dma_rx_wr_en  ? {4'b0000, s_axis_tkeep} : wr_mask_s3;
wire [63:0] wr_data_mux = axi_img_wr_en ? {56'd0, axi_img_wr_data} :
                          dma_rx_wr_en  ? {32'd0, s_axis_tdata}    : wr_data_s3;

act_sram u_abuf (
    .clk(clk),
    .rst_n(rst_n_abuf),
    .buf_sel(buf_sel_mux),
    .wr_en(wr_en_mux),
    .wr_addr(wr_addr_mux),
    .wr_mask(wr_mask_mux),
    .wr_data(wr_data_mux),
    .rd_addr(act_rd_addr_s0),
    .rd_data(act_rd_data)
);

argmax_10 u_argmax (
    .clk(clk),
    .rst_n(rst_n_ctrl),
    .start(eff_npu_start),
    .in_valid(argmax_in_valid),
    .logit(argmax_logit),
    .digit_out(digit_out),
    .out_valid()
);

endmodule
