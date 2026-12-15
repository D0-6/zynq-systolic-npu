module weight_rom #(
    parameter DATA_WIDTH=8,
    parameter ADDR_WIDTH=14, 
    parameter DEPTH=9064,
    parameter MEM_FILE = "D:/Projects/EDI-NPU/verilog/weights.mem" 
)(
    input clk, 
    input wire [ADDR_WIDTH-1:0] addr, 
    output reg [DATA_WIDTH-1:0] data
);

reg [DATA_WIDTH-1:0] rom [0:DEPTH-1];

initial $readmemh(MEM_FILE, rom);

always @(posedge clk)
begin
    data <= rom[addr];
end

endmodule