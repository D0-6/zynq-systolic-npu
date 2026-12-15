// requantize.v
// Fixed-point scaling from 32-bit accumulator to 8-bit activation:
// Formula: out = clip(round((acc * M) >>> SHIFT), 0, 127)
module requantize #(
    parameter DEFAULT_M     = 2378,   // Conv1 default
    parameter DEFAULT_SHIFT = 20
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire                   in_valid,
    input  wire signed [31:0]     acc,
    input  wire [15:0]            mult_m,     // Dynamically selectable multiplier M
    output reg                    out_valid,
    output reg signed [7:0]       out_data
);

wire signed [16:0] m_val = (mult_m != 16'd0) ? $signed({1'b0, mult_m}) : $signed(DEFAULT_M);
wire signed [47:0] scaled = $signed(acc) * m_val;
// Fixed-point rounding: add half of 2^SHIFT before shifting
wire signed [47:0] rounded = scaled + 48'sd524288; // 1 << 19
wire signed [31:0] shifted = rounded >>> DEFAULT_SHIFT;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        out_data  <= 8'sd0;
        out_valid <= 1'b0;
    end
    else begin
        out_valid <= in_valid;
        if (in_valid) begin
            if      (shifted > 32'sd127) out_data <= 8'sd127;
            else if (shifted < 32'sd0)   out_data <= 8'sd0;
            else                         out_data <= shifted[7:0];
        end
    end
end

endmodule
