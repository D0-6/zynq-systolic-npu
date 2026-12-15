// act_sram.v - 8-bank interleaved ping-pong activation SRAM (64-bit/cycle)
// buf_sel=0: read Bank A / write Bank B; buf_sel=1: read Bank B / write Bank A
module act_sram (
    input wire clk,
    input wire rst_n,
    input wire buf_sel,
    input wire wr_en,
    input wire [10:0] wr_addr,
    input wire [7:0] wr_mask,
    input wire [63:0] wr_data,
    input wire [10:0] rd_addr,
    output wire [63:0] rd_data
);

(* ram_style = "distributed" *) reg [7:0] mem_A0 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A1 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A2 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A3 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A4 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A5 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A6 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_A7 [0:255];

(* ram_style = "distributed" *) reg [7:0] mem_B0 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B1 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B2 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B3 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B4 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B5 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B6 [0:255];
(* ram_style = "distributed" *) reg [7:0] mem_B7 [0:255];

// Unaligned byte-masked write scatter across banks 0..7
wire [2:0] wr_off = wr_addr[2:0];
wire [7:0] wr_row = wr_addr[10:3];

wire [2:0] w_lane [0:7];
wire [7:0] w_word [0:7];
wire w_en [0:7];
wire [7:0] w_byte [0:7];

genvar b;
generate
    for (b = 0; b < 8; b = b + 1) begin : wr_map
        assign w_lane[b] = (b[2:0] - wr_off);
        assign w_word[b] = (b[2:0] < wr_off) ? (wr_row + 8'd1) : wr_row;
        assign w_en[b] = wr_en && wr_mask[w_lane[b]];
        assign w_byte[b] = wr_data[(w_lane[b] * 8) +: 8];
    end
endgenerate

always @(posedge clk) begin
    if (buf_sel == 1'b0) begin
        if (w_en[0]) mem_B0[w_word[0]] <= w_byte[0];
        if (w_en[1]) mem_B1[w_word[1]] <= w_byte[1];
        if (w_en[2]) mem_B2[w_word[2]] <= w_byte[2];
        if (w_en[3]) mem_B3[w_word[3]] <= w_byte[3];
        if (w_en[4]) mem_B4[w_word[4]] <= w_byte[4];
        if (w_en[5]) mem_B5[w_word[5]] <= w_byte[5];
        if (w_en[6]) mem_B6[w_word[6]] <= w_byte[6];
        if (w_en[7]) mem_B7[w_word[7]] <= w_byte[7];
    end else begin
        if (w_en[0]) mem_A0[w_word[0]] <= w_byte[0];
        if (w_en[1]) mem_A1[w_word[1]] <= w_byte[1];
        if (w_en[2]) mem_A2[w_word[2]] <= w_byte[2];
        if (w_en[3]) mem_A3[w_word[3]] <= w_byte[3];
        if (w_en[4]) mem_A4[w_word[4]] <= w_byte[4];
        if (w_en[5]) mem_A5[w_word[5]] <= w_byte[5];
        if (w_en[6]) mem_A6[w_word[6]] <= w_byte[6];
        if (w_en[7]) mem_A7[w_word[7]] <= w_byte[7];
    end
end

// 1-cycle sync read with barrel rotation for unaligned rd_addr
wire [2:0] rd_off = rd_addr[2:0];
wire [7:0] rd_row = rd_addr[10:3];
wire [7:0] r_word [0:7];

generate
    for (b = 0; b < 8; b = b + 1) begin : rd_map
        assign r_word[b] = (b[2:0] < rd_off) ? (rd_row + 8'd1) : rd_row;
    end
endgenerate

reg [7:0] raw_rd [0:7];
reg [2:0] rd_off_s1;
integer k;

always @(posedge clk) begin
    if (!rst_n) begin
        rd_off_s1 <= 3'd0;
        for (k = 0; k < 8; k = k + 1)
            raw_rd[k] <= 8'd0;
    end else begin
        rd_off_s1 <= rd_off;
        if (buf_sel == 1'b0) begin
            raw_rd[0] <= mem_A0[r_word[0]];
            raw_rd[1] <= mem_A1[r_word[1]];
            raw_rd[2] <= mem_A2[r_word[2]];
            raw_rd[3] <= mem_A3[r_word[3]];
            raw_rd[4] <= mem_A4[r_word[4]];
            raw_rd[5] <= mem_A5[r_word[5]];
            raw_rd[6] <= mem_A6[r_word[6]];
            raw_rd[7] <= mem_A7[r_word[7]];
        end else begin
            raw_rd[0] <= mem_B0[r_word[0]];
            raw_rd[1] <= mem_B1[r_word[1]];
            raw_rd[2] <= mem_B2[r_word[2]];
            raw_rd[3] <= mem_B3[r_word[3]];
            raw_rd[4] <= mem_B4[r_word[4]];
            raw_rd[5] <= mem_B5[r_word[5]];
            raw_rd[6] <= mem_B6[r_word[6]];
            raw_rd[7] <= mem_B7[r_word[7]];
        end
    end
end

genvar lane;
generate
    for (lane = 0; lane < 8; lane = lane + 1) begin : rot_out
        wire [2:0] sel_bank = rd_off_s1 + lane[2:0];
        assign rd_data[(lane * 8) +: 8] = raw_rd[sel_bank];
    end
endgenerate

endmodule
