// relu_unit.v

module relu #(
    parameter Data_Width = 16
)(
    input  wire                      clk,
    input  wire                      rst_n,     
    input  wire                      in_valid,
    output reg                       out_valid,
    input  wire signed [Data_Width-1:0] in_data,
    output reg  signed [Data_Width-1:0] out_data
);

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin                          
        out_data  <= {Data_Width{1'b0}};
        out_valid <= 1'b0;
    end
    else begin
        out_valid <= in_valid;
        if (in_valid)
            // Pass through if positive, clamp to 0 if negative (MSB=1)
            out_data <= in_data[Data_Width-1] ? {Data_Width{1'b0}} : in_data;
    end
end

endmodule
