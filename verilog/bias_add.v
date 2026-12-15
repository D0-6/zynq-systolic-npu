module bias_add (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        in_valid,
    input  wire signed [31:0] acc,
    input  wire signed [31:0] bias,
    output reg  signed [31:0] out_data,
    output reg                out_valid
);

always @(posedge clk or negedge rst_n)
begin
    if(!rst_n)
    begin
        out_data <= 0;
        out_valid <=0;
    end

    else
    begin
        out_valid <= in_valid;
        if(in_valid)
        begin
            out_data <= acc + bias;

        end

    end

end
endmodule