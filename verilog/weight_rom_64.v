// weight_rom_64.v - 64-bit synchronous weight ROM (8 INT8 weights/cycle)
module weight_rom_64 #(
    parameter DEPTH = 1133,
    parameter MEM_FILE = "D:/Projects/EDI-NPU/verilog/weights_64.mem"
)(
    input wire clk,
    input wire [10:0] addr,
    output reg [63:0] data
);

(* rom_style = "block" *) reg [63:0] rom [0:DEPTH-1];

initial $readmemh(MEM_FILE, rom);

always @(posedge clk) begin
    data <= rom[addr];
end

endmodule
