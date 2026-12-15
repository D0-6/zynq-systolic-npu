// pe_int8.v - Signed INT8 MAC processing element (sync reset for DSP48E1 mapping)
(* use_dsp = "yes" *)
(* DONT_TOUCH = "yes" *)
module pe_int8 (
    input wire clk,
    input wire rst_n,
    input wire acc_clear,
    input wire mac_en,
    input wire signed [7:0] a,
    input wire signed [7:0] b,
    output reg signed [7:0] a_out,
    output reg signed [7:0] b_out,
    output reg signed [31:0] acc
);

(* use_dsp = "yes" *) wire signed [15:0] product = a * b;

always @(posedge clk) begin
    if (!rst_n) begin
        acc <= 32'sd0;
        a_out <= 8'sd0;
        b_out <= 8'sd0;
    end else begin
        a_out <= a;
        b_out <= b;

        if (acc_clear)
            acc <= {{16{product[15]}}, product};
        else if (mac_en)
            acc <= acc + {{16{product[15]}}, product};
    end
end

endmodule
