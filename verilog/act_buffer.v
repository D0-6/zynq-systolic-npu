// act_buffer.v
// Dual-port activation buffer with double-buffering via buf_sel.

module act_buffer #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 1568,
    parameter ADDR_WIDTH = 11       
)(
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire                   wr_en,
    input  wire                   buf_sel,
    input  wire [ADDR_WIDTH-1:0]  wr_addr,
    input  wire [DATA_WIDTH-1:0]  wr_data,
    input  wire [ADDR_WIDTH-1:0]  rd_addr,
    output reg  [DATA_WIDTH-1:0]  rd_data
);

reg [DATA_WIDTH-1:0] mem_A [0:DEPTH-1];
reg [DATA_WIDTH-1:0] mem_B [0:DEPTH-1];

// Write port
always @(posedge clk) begin
    if (wr_en) begin
        if (buf_sel == 1'b0)
            mem_B[wr_addr] <= wr_data;  
        else
            mem_A[wr_addr] <= wr_data;  
    end
end

// Read port
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        rd_data <= {DATA_WIDTH{1'b0}};
    else begin
        if (buf_sel == 1'b0)
            rd_data <= mem_A[rd_addr];  
        else
            rd_data <= mem_B[rd_addr];  
    end
end

endmodule
