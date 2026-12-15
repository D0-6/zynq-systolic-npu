// systolic_core.v - 8x8 systolic array with input skew and staggered capture
(* DONT_TOUCH = "yes" *)
module systolic_core (
    input wire clk,
    input wire rst_n,
    input wire acc_clear,
    input wire mac_en,
    input wire dot_last,
    input wire signed [63:0] a_in,
    input wire signed [63:0] b_in,
    output reg res_valid,
    output reg signed [2047:0] res_out,
    output wire signed [2047:0] pe_acc_live,
    output reg [63:0] pe_active_mask
);

// Triangular skew delays (0..7 cycles) along rows and columns
wire signed [7:0] a_skewed [0:7];
wire signed [7:0] b_skewed [0:7];

reg signed [7:0] a_delay_1 [0:0];
reg signed [7:0] a_delay_2 [0:1];
reg signed [7:0] a_delay_3 [0:2];
reg signed [7:0] a_delay_4 [0:3];
reg signed [7:0] a_delay_5 [0:4];
reg signed [7:0] a_delay_6 [0:5];
reg signed [7:0] a_delay_7 [0:6];

reg signed [7:0] b_delay_1 [0:0];
reg signed [7:0] b_delay_2 [0:1];
reg signed [7:0] b_delay_3 [0:2];
reg signed [7:0] b_delay_4 [0:3];
reg signed [7:0] b_delay_5 [0:4];
reg signed [7:0] b_delay_6 [0:5];
reg signed [7:0] b_delay_7 [0:6];

integer d;
always @(posedge clk) begin
    if (!rst_n) begin
        a_delay_1[0] <= 8'sd0;
        b_delay_1[0] <= 8'sd0;
        for (d = 0; d < 2; d = d + 1) begin a_delay_2[d] <= 8'sd0; b_delay_2[d] <= 8'sd0; end
        for (d = 0; d < 3; d = d + 1) begin a_delay_3[d] <= 8'sd0; b_delay_3[d] <= 8'sd0; end
        for (d = 0; d < 4; d = d + 1) begin a_delay_4[d] <= 8'sd0; b_delay_4[d] <= 8'sd0; end
        for (d = 0; d < 5; d = d + 1) begin a_delay_5[d] <= 8'sd0; b_delay_5[d] <= 8'sd0; end
        for (d = 0; d < 6; d = d + 1) begin a_delay_6[d] <= 8'sd0; b_delay_6[d] <= 8'sd0; end
        for (d = 0; d < 7; d = d + 1) begin a_delay_7[d] <= 8'sd0; b_delay_7[d] <= 8'sd0; end
    end else begin
        a_delay_1[0] <= a_in[1*8 +: 8];
        b_delay_1[0] <= b_in[1*8 +: 8];

        a_delay_2[0] <= a_in[2*8 +: 8]; a_delay_2[1] <= a_delay_2[0];
        b_delay_2[0] <= b_in[2*8 +: 8]; b_delay_2[1] <= b_delay_2[0];

        a_delay_3[0] <= a_in[3*8 +: 8]; for (d = 1; d < 3; d = d + 1) a_delay_3[d] <= a_delay_3[d-1];
        b_delay_3[0] <= b_in[3*8 +: 8]; for (d = 1; d < 3; d = d + 1) b_delay_3[d] <= b_delay_3[d-1];

        a_delay_4[0] <= a_in[4*8 +: 8]; for (d = 1; d < 4; d = d + 1) a_delay_4[d] <= a_delay_4[d-1];
        b_delay_4[0] <= b_in[4*8 +: 8]; for (d = 1; d < 4; d = d + 1) b_delay_4[d] <= b_delay_4[d-1];

        a_delay_5[0] <= a_in[5*8 +: 8]; for (d = 1; d < 5; d = d + 1) a_delay_5[d] <= a_delay_5[d-1];
        b_delay_5[0] <= b_in[5*8 +: 8]; for (d = 1; d < 5; d = d + 1) b_delay_5[d] <= b_delay_5[d-1];

        a_delay_6[0] <= a_in[6*8 +: 8]; for (d = 1; d < 6; d = d + 1) a_delay_6[d] <= a_delay_6[d-1];
        b_delay_6[0] <= b_in[6*8 +: 8]; for (d = 1; d < 6; d = d + 1) b_delay_6[d] <= b_delay_6[d-1];

        a_delay_7[0] <= a_in[7*8 +: 8]; for (d = 1; d < 7; d = d + 1) a_delay_7[d] <= a_delay_7[d-1];
        b_delay_7[0] <= b_in[7*8 +: 8]; for (d = 1; d < 7; d = d + 1) b_delay_7[d] <= b_delay_7[d-1];
    end
end

assign a_skewed[0] = a_in[0*8 +: 8];
assign a_skewed[1] = a_delay_1[0];
assign a_skewed[2] = a_delay_2[1];
assign a_skewed[3] = a_delay_3[2];
assign a_skewed[4] = a_delay_4[3];
assign a_skewed[5] = a_delay_5[4];
assign a_skewed[6] = a_delay_6[5];
assign a_skewed[7] = a_delay_7[6];

assign b_skewed[0] = b_in[0*8 +: 8];
assign b_skewed[1] = b_delay_1[0];
assign b_skewed[2] = b_delay_2[1];
assign b_skewed[3] = b_delay_3[2];
assign b_skewed[4] = b_delay_4[3];
assign b_skewed[5] = b_delay_5[4];
assign b_skewed[6] = b_delay_6[5];
assign b_skewed[7] = b_delay_7[6];

// Diagonal control wave matching r+c arrival latency
reg [14:1] clr_wave;
reg [14:1] en_wave;
reg [14:1] last_wave;
reg [14:0] cap_wave;  // 1 cycle past last_wave so PE acc settles before capture

wire [14:0] clr_pipe = {clr_wave, acc_clear};
wire [14:0] en_pipe = {en_wave, mac_en};
wire [14:0] last_pipe = {last_wave, (dot_last & mac_en)};

integer w;
always @(posedge clk) begin
    if (!rst_n) begin
        clr_wave <= 14'd0;
        en_wave <= 14'd0;
        last_wave <= 14'd0;
        cap_wave <= 15'd0;
    end else begin
        clr_wave[1] <= acc_clear;
        en_wave[1] <= mac_en;
        last_wave[1] <= dot_last & mac_en;
        for (w = 2; w <= 14; w = w + 1) begin
            clr_wave[w] <= clr_wave[w-1];
            en_wave[w] <= en_wave[w-1];
            last_wave[w] <= last_wave[w-1];
        end
        for (w = 0; w <= 14; w = w + 1) begin
            cap_wave[w] <= last_pipe[w];
        end
    end
end

// Replicated per-row resets to limit fanout at 100 MHz
(* equivalent_register_removal = "no" *) (* DONT_TOUCH = "yes" *) reg [7:0] rst_n_pe;
(* equivalent_register_removal = "no" *) (* DONT_TOUCH = "yes" *) reg [7:0] rst_n_cap;

integer r_rst;
always @(posedge clk) begin
    for (r_rst = 0; r_rst < 8; r_rst = r_rst + 1) begin
        rst_n_pe[r_rst] <= rst_n;
        rst_n_cap[r_rst] <= rst_n;
    end
end

wire signed [7:0] a_wire [0:71];
wire signed [7:0] b_wire [0:71];

genvar i, j;
generate
    for (i = 0; i < 8; i = i + 1) begin : a_bnd
        assign a_wire[i * 9 + 0] = a_skewed[i];
    end
    for (j = 0; j < 8; j = j + 1) begin : b_bnd
        assign b_wire[0 * 8 + j] = b_skewed[j];
    end

    for (i = 0; i < 8; i = i + 1) begin : row
        for (j = 0; j < 8; j = j + 1) begin : col
            (* DONT_TOUCH = "yes" *)
            pe_int8 pe (
                .clk(clk),
                .rst_n(rst_n_pe[i]),
                .acc_clear(clr_pipe[i + j]),
                .mac_en(en_pipe[i + j]),
                .a(a_wire[i * 9 + j]),
                .a_out(a_wire[i * 9 + (j + 1)]),
                .b(b_wire[i * 8 + j]),
                .b_out(b_wire[(i + 1) * 8 + j]),
                .acc(pe_acc_live[((i * 8 + j) * 32) +: 32])
            );
        end
    end
endgenerate

// Latch each PE result as cap_wave reaches r+c
generate
    for (i = 0; i < 8; i = i + 1) begin : cap_row
        for (j = 0; j < 8; j = j + 1) begin : cap_col
            always @(posedge clk) begin
                if (!rst_n_cap[i]) begin
                    res_out[((i * 8 + j) * 32) +: 32] <= 32'sd0;
                end else if (cap_wave[i + j]) begin
                    res_out[((i * 8 + j) * 32) +: 32] <= pe_acc_live[((i * 8 + j) * 32) +: 32];
                end
            end
        end
    end
endgenerate

integer p;
always @(posedge clk) begin
    if (!rst_n) begin
        res_valid <= 1'b0;
        pe_active_mask <= 64'd0;
    end else begin
        res_valid <= cap_wave[14];

        for (p = 0; p < 64; p = p + 1) begin
            if (pe_acc_live[(p * 32) +: 32] != 32'sd0)
                pe_active_mask[p] <= 1'b1;
        end
    end
end

endmodule
