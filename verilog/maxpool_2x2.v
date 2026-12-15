// maxpool_2x2.v

module maxpool2x2 #(
    parameter Data_Width = 8
)(
    input  wire                      clk,
    input  wire                      rst_n,     
    input  wire                      in_valid,
    input  wire [7:0]                p00,
    input  wire [7:0]                p01,
    input  wire [7:0]                p10,
    input  wire [7:0]                p11,
    output reg  [7:0]                out_data,
    output reg                       out_valid
);

// FIX: Combinational max logic — no blocking assignments in clocked block
wire [7:0] max_top = (p00 > p01) ? p00 : p01;
wire [7:0] max_bot = (p10 > p11) ? p10 : p11;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin                           
        out_data  <= 8'd0;
        out_valid <= 1'b0;
    end
    else begin        out_valid <= in_valid;
        if (in_valid)
            out_data <= (max_top > max_bot) ? max_top : max_bot;
    end
end

endmodule
