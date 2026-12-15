// systolic_8x8_array.v

// 8x8 2D Systolic Processing Element Array for INT8 Matrix MAC.
// Preserves all 64 PEs across synthesis and implementation via DONT_TOUCH.

(* DONT_TOUCH = "yes" *)
module sys_8x8_array (
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     acc_clear,
    input  wire                     mac_en,
    input  wire signed [63:0]       a_in,    // 8x 8-bit inputs
    input  wire signed [63:0]       b_in,    // 8x 8-bit inputs
    output wire signed [2047:0]     acc_out  // 64x 32-bit accumulators
);

// a_wire: 8 rows x 9 columns (8*9 = 72 elements of 8-bit = 576 bits)
// Index: (i * 9 + j)
wire signed [7:0] a_wire [0:71];

// b_wire: 9 rows x 8 columns (9*8 = 72 elements of 8-bit = 576 bits)
// Index: (i * 8 + j)
wire signed [7:0] b_wire [0:71];

genvar i, j;
generate
    // Connect array boundary inputs
    for (i = 0; i < 8; i = i + 1) begin : a_boundary
        assign a_wire[i * 9 + 0] = a_in[i * 8 +: 8];
    end

    for (j = 0; j < 8; j = j + 1) begin : b_boundary
        assign b_wire[0 * 8 + j] = b_in[j * 8 +: 8];
    end

    // 8x8 PE grid (64 processing elements)
    for (i = 0; i < 8; i = i + 1) begin : row
        for (j = 0; j < 8; j = j + 1) begin : col
            (* DONT_TOUCH = "yes" *)
            pe_int8 pe (
                .clk       (clk),
                .rst_n     (rst_n),
                .acc_clear (acc_clear),
                .mac_en    (mac_en),
                .a         (a_wire[i * 9 + j]),
                .a_out     (a_wire[i * 9 + (j + 1)]),
                .b         (b_wire[i * 8 + j]),
                .b_out     (b_wire[(i + 1) * 8 + j]),
                .acc       (acc_out[((i * 8 + j) * 32) +: 32])
            );
        end
    end
endgenerate

endmodule
