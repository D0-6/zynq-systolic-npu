// addr_gen.v - Tile and address generator for Conv1, Conv2, and Linear
// Conv layers process 8 pixels x 8 out-channels; Linear processes 8 features/cycle.
// Waits on s2_tile_done between tiles so Stage 2 writeback never overlaps Stage 0 reads.
module addr_gen (
    input wire clk,
    input wire rst_n,
    input wire start,
    input wire [1:0] layer,
    input wire s2_tile_done,

    output reg s0_valid,
    output reg mac_en,
    output reg acc_clear,
    output reg dot_last,
    output reg h_shift_pad,
    output reg [7:0] lane_valid,
    output reg [10:0] weight_addr,
    output reg [10:0] act_rd_addr,

    output reg pool_dh,
    output reg [3:0] ph_out,
    output reg [3:0] pw_base_out,
    output reg [7:0] wr_mask_out,
    output reg oc_grp_out,
    output reg [3:0] oc_lin_out,
    output reg [15:0] mult_m,
    output reg logit_valid,
    output reg done
);

localparam ST_IDLE = 2'd0;
localparam ST_RUN_TAP = 2'd1;
localparam ST_WAIT_TILE = 2'd2;
localparam ST_DONE = 2'd3;

reg [1:0] st;

reg [3:0] ph;
reg [1:0] ow_grp;
reg oc_grp;
reg dh;
reg [2:0] ic;
reg [1:0] kh, kw;
reg [3:0] oc_lin;
reg [6:0] lin_grp;

reg v_pad_c;
reg h_shift_c;
reg [7:0] lane_mask_c;
reg [10:0] rd_addr_c;
reg [10:0] w_addr_c;
reg is_tap0_c;
reg is_last_c;

wire [4:0] ow_base_c1 = {ow_grp, 3'b000};
wire [4:0] c1_oh = {ph, dh};
wire [4:0] c1_r = c1_oh + {3'd0, kh} - 5'd1;

wire [3:0] ow_base_c2 = {ow_grp[0], 3'b000};
wire [3:0] c2_oh = {ph[2:0], dh};
wire [3:0] c2_r = c2_oh + {2'd0, kh} - 4'd1;

integer r;
integer c_in_idx;

always @(*) begin
    v_pad_c = 1'b0;
    h_shift_c = 1'b0;
    lane_mask_c = 8'h00;
    rd_addr_c = 11'd0;
    w_addr_c = 11'd0;
    is_tap0_c = 1'b0;
    is_last_c = 1'b0;

    case (layer)
        2'b00: begin
            v_pad_c = (c1_oh == 5'd0 && kh == 2'd0) || (c1_oh == 5'd27 && kh == 2'd2);
            h_shift_c = (ow_grp == 2'd0 && kw == 2'd0);
            w_addr_c = {7'd0, kh} * 11'd3 + {9'd0, kw};
            is_tap0_c = (kh == 2'd0 && kw == 2'd0);
            is_last_c = (kh == 2'd2 && kw == 2'd2);

            if (v_pad_c) begin
                rd_addr_c = 11'd0;
                lane_mask_c = 8'h00;
            end else begin
                rd_addr_c = ({6'd0, c1_r} * 11'd28) +
                            (h_shift_c ? 11'd0 : ({6'd0, ow_base_c1} + {9'd0, kw} - 11'd1));
                for (r = 0; r < 8; r = r + 1) begin
                    c_in_idx = ow_base_c1 + r + kw - 1;
                    if (c_in_idx >= 0 && c_in_idx < 28)
                        lane_mask_c[r] = 1'b1;
                end
            end
        end

        2'b01: begin
            v_pad_c = (c2_oh == 4'd0 && kh == 2'd0) || (c2_oh == 4'd13 && kh == 2'd2);
            h_shift_c = (ow_grp[0] == 1'b0 && kw == 2'd0);
            w_addr_c = 11'd9 + (oc_grp ? 11'd72 : 11'd0) + ({8'd0, ic} * 11'd9) + ({9'd0, kh} * 11'd3) + {9'd0, kw};
            is_tap0_c = (ic == 3'd0 && kh == 2'd0 && kw == 2'd0);
            is_last_c = (ic == 3'd7 && kh == 2'd2 && kw == 2'd2);

            if (v_pad_c) begin
                rd_addr_c = 11'd0;
                lane_mask_c = 8'h00;
            end else begin
                rd_addr_c = (({8'd0, ic} * 11'd196) + ({7'd0, c2_r} * 11'd14)) +
                            (h_shift_c ? 11'd0 : ({7'd0, ow_base_c2} + {9'd0, kw} - 11'd1));
                for (r = 0; r < 8; r = r + 1) begin
                    c_in_idx = ow_base_c2 + r + kw - 1;
                    if (c_in_idx >= 0 && c_in_idx < 14)
                        lane_mask_c[r] = 1'b1;
                end
            end
        end

        2'b10: begin
            v_pad_c = 1'b0;
            h_shift_c = 1'b0;
            lane_mask_c = 8'hFF;
            rd_addr_c = {1'b0, lin_grp, 3'b000};
            w_addr_c = 11'd153 + ({7'd0, oc_lin} * 11'd98) + {4'd0, lin_grp};
            is_tap0_c = (lin_grp == 7'd0);
            is_last_c = (lin_grp == 7'd97);
        end

        default: ;
    endcase
end

always @(posedge clk) begin
    if (!rst_n) begin
        st <= ST_IDLE;
        s0_valid <= 1'b0;
        mac_en <= 1'b0;
        acc_clear <= 1'b0;
        dot_last <= 1'b0;
        h_shift_pad <= 1'b0;
        lane_valid <= 8'h00;
        weight_addr <= 11'd0;
        act_rd_addr <= 11'd0;
        pool_dh <= 1'b0;
        ph_out <= 4'd0;
        pw_base_out <= 4'd0;
        wr_mask_out <= 8'h00;
        oc_grp_out <= 1'b0;
        oc_lin_out <= 4'd0;
        mult_m <= 16'd0;
        logit_valid <= 1'b0;
        done <= 1'b0;

        ph <= 4'd0;
        ow_grp <= 2'd0;
        oc_grp <= 1'b0;
        dh <= 1'b0;
        ic <= 3'd0;
        kh <= 2'd0;
        kw <= 2'd0;
        oc_lin <= 4'd0;
        lin_grp <= 7'd0;
    end else begin
        done <= 1'b0;

        if (start) begin
            st <= ST_RUN_TAP;
            s0_valid <= 1'b0;
            mac_en <= 1'b0;
            acc_clear <= 1'b0;
            dot_last <= 1'b0;
            logit_valid <= 1'b0;
            ph <= 4'd0;
            ow_grp <= 2'd0;
            oc_grp <= 1'b0;
            dh <= 1'b0;
            ic <= 3'd0;
            kh <= 2'd0;
            kw <= 2'd0;
            oc_lin <= 4'd0;
            lin_grp <= 7'd0;
        end else begin
            case (st)
                ST_IDLE: begin
                    s0_valid <= 1'b0;
                    mac_en <= 1'b0;
                    acc_clear <= 1'b0;
                    dot_last <= 1'b0;
                    logit_valid <= 1'b0;
                end

                ST_RUN_TAP: begin
                    s0_valid <= 1'b1;
                    mac_en <= 1'b1;
                    acc_clear <= is_tap0_c;
                    dot_last <= is_last_c;
                    h_shift_pad <= h_shift_c;
                    lane_valid <= lane_mask_c;
                    weight_addr <= w_addr_c;
                    act_rd_addr <= rd_addr_c;

                    pool_dh <= dh;
                    ph_out <= ph;
                    oc_grp_out <= oc_grp;
                    oc_lin_out <= oc_lin;

                    if (layer == 2'b00) begin
                        mult_m <= 16'd2378;
                        pw_base_out <= {ow_grp, 2'b00};
                        wr_mask_out <= (ow_grp == 2'd3) ? 8'b0000_0011 : 8'b0000_1111;
                        logit_valid <= 1'b0;
                    end else if (layer == 2'b01) begin
                        mult_m <= 16'd1277;
                        pw_base_out <= {1'b0, ow_grp[0], 2'b00};
                        wr_mask_out <= ow_grp[0] ? 8'b0000_0111 : 8'b0000_1111;
                        logit_valid <= 1'b0;
                    end else begin
                        mult_m <= 16'd0;
                        pw_base_out <= 4'd0;
                        wr_mask_out <= 8'h00;
                        logit_valid <= is_last_c;
                    end

                    if (is_last_c) begin
                        st <= ST_WAIT_TILE;
                    end else begin
                        if (layer == 2'b00) begin
                            if (kw == 2'd2) begin
                                kw <= 2'd0;
                                kh <= kh + 1'b1;
                            end else begin
                                kw <= kw + 1'b1;
                            end
                        end else if (layer == 2'b01) begin
                            if (kw == 2'd2) begin
                                kw <= 2'd0;
                                if (kh == 2'd2) begin
                                    kh <= 2'd0;
                                    ic <= ic + 1'b1;
                                end else begin
                                    kh <= kh + 1'b1;
                                end
                            end else begin
                                kw <= kw + 1'b1;
                            end
                        end else begin
                            lin_grp <= lin_grp + 1'b1;
                        end
                    end
                end

                ST_WAIT_TILE: begin
                    s0_valid <= 1'b0;
                    mac_en <= 1'b0;
                    acc_clear <= 1'b0;
                    dot_last <= 1'b0;
                    logit_valid <= 1'b0;

                    if (s2_tile_done) begin
                        kw <= 2'd0;
                        kh <= 2'd0;
                        ic <= 3'd0;
                        lin_grp <= 7'd0;

                        if (layer == 2'b00) begin
                            if (dh == 1'b1) begin
                                dh <= 1'b0;
                                if (ow_grp == 2'd3) begin
                                    ow_grp <= 2'd0;
                                    if (ph == 4'd13) begin
                                        ph <= 4'd0;
                                        st <= ST_DONE;
                                        done <= 1'b1;
                                    end else begin
                                        ph <= ph + 1'b1;
                                        st <= ST_RUN_TAP;
                                    end
                                end else begin
                                    ow_grp <= ow_grp + 1'b1;
                                    st <= ST_RUN_TAP;
                                end
                            end else begin
                                dh <= 1'b1;
                                st <= ST_RUN_TAP;
                            end
                        end else if (layer == 2'b01) begin
                            if (dh == 1'b1) begin
                                dh <= 1'b0;
                                if (ow_grp[0] == 1'b1) begin
                                    ow_grp <= 2'd0;
                                    if (oc_grp == 1'b1) begin
                                        oc_grp <= 1'b0;
                                        if (ph == 4'd6) begin
                                            ph <= 4'd0;
                                            st <= ST_DONE;
                                            done <= 1'b1;
                                        end else begin
                                            ph <= ph + 1'b1;
                                            st <= ST_RUN_TAP;
                                        end
                                    end else begin
                                        oc_grp <= 1'b1;
                                        st <= ST_RUN_TAP;
                                    end
                                end else begin
                                    ow_grp[0] <= 1'b1;
                                    st <= ST_RUN_TAP;
                                end
                            end else begin
                                dh <= 1'b1;
                                st <= ST_RUN_TAP;
                            end
                        end else begin
                            if (oc_lin == 4'd9) begin
                                oc_lin <= 4'd0;
                                st <= ST_DONE;
                                done <= 1'b1;
                            end else begin
                                oc_lin <= oc_lin + 1'b1;
                                st <= ST_RUN_TAP;
                            end
                        end
                    end
                end

                ST_DONE: begin
                    s0_valid <= 1'b0;
                    st <= ST_IDLE;
                end

                default: st <= ST_IDLE;
            endcase
        end
    end
end

endmodule
