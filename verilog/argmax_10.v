// argmax_10.v
// Tracks maximum of 10 sequential 32-bit signed logits and outputs predicted class (0..9).
module argmax_10 (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,
    input  wire               in_valid,
    input  wire signed [31:0] logit,
    output reg  [3:0]         digit_out,
    output reg                out_valid
);

reg signed [31:0] max_val;
reg        [3:0]  max_idx;
reg        [3:0]  count;

always @(posedge clk) begin
    if (!rst_n) begin
        digit_out <= 4'd0;
        out_valid <= 1'b0;
        count     <= 4'd0;
        max_val   <= 32'sh80000000;
        max_idx   <= 4'd0;
    end else if (start) begin
        out_valid <= 1'b0;
        count     <= 4'd0;
        max_val   <= 32'sh80000000;
        max_idx   <= 4'd0;
    end else begin
        out_valid <= 1'b0;

        if (in_valid) begin
            if (logit > max_val) begin
                max_val <= logit;
                max_idx <= count;
            end

            if (count == 4'd9) begin
                digit_out <= (logit > max_val) ? count : max_idx;
                out_valid <= 1'b1;
                count     <= 4'd0;
                max_val   <= 32'sh80000000;
                max_idx   <= 4'd0;
            end else begin
                count <= count + 1'b1;
            end
        end
    end
end

endmodule
