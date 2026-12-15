`timescale 1ns/1ps
module tb_act_buffer;

reg clk, rst_n, wr_en, buf_sel;
reg [11:0] wr_addr, rd_addr;
reg [7:0] wr_data;
wire [7:0] rd_data;

act_buffer #(.DATA_WIDTH(8), .DEPTH(1568), .ADDR_WIDTH(12)) dut (
    .clk(clk),
    .rst_n(rst_n),
    .wr_en(wr_en),
    .buf_sel(buf_sel),
    .wr_addr(wr_addr),
    .wr_data(wr_data),
    .rd_addr(rd_addr),
    .rd_data(rd_data)
);

initial clk = 0;
always #5 clk = ~clk;

initial begin
    rst_n = 0;
    wr_en = 0;
    buf_sel = 0;
    wr_addr = 0;
    rd_addr = 0;
    wr_data = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: buf_sel=0 -> write to B, read from A
    buf_sel = 0;
    wr_en = 1;
    wr_addr = 10;
    wr_data = 8'hAB;
    @(posedge clk); #1;
    wr_en = 0;

    // Read from mem_A[10] — should NOT be 0xAB
    rd_addr = 10;
    @(posedge clk); #1;
    if (rd_data !== 8'hAB)
        $display("PASS T1: read from A, wrote to B — different buffers");
    else
        $display("FAIL T1: buffers not separate");

    // T2: swap buf_sel -> read from B (should get 0xAB)
    buf_sel = 1;
    rd_addr = 10;
    @(posedge clk); #1;
    if (rd_data === 8'hAB)
        $display("PASS T2: ping-pong swap works, rd_data=0x%0h", rd_data);
    else
        $display("FAIL T2: expected 0xAB got 0x%0h", rd_data);

    // T3: write to mem_A (buf_sel=1 -> write A)
    buf_sel = 1;
    wr_en = 1;
    wr_addr = 20;
    wr_data = 8'h55;
    @(posedge clk); #1;
    wr_en = 0;

    // Read from mem_A (buf_sel=0 -> read A)
    buf_sel = 0;
    rd_addr = 20;
    @(posedge clk); #1;
    if (rd_data === 8'h55)
        $display("PASS T3: write A, read A correct");
    else
        $display("FAIL T3: expected 0x55 got 0x%0h", rd_data);

    // T4: address 0 boundary
    buf_sel = 0;
    wr_en = 1;
    wr_addr = 0;
    wr_data = 8'hFF;
    @(posedge clk); #1;
    wr_en = 0;
    buf_sel = 1;
    rd_addr = 0;
    @(posedge clk); #1;
    if (rd_data === 8'hFF)
        $display("PASS T4: address 0 boundary");
    else
        $display("FAIL T4: addr 0 got 0x%0h", rd_data);

    // T5: address DEPTH-1 boundary
    buf_sel = 0;
    wr_en = 1;
    wr_addr = 1567;
    wr_data = 8'h77;
    @(posedge clk); #1;
    wr_en = 0;
    buf_sel = 1;
    rd_addr = 1567;
    @(posedge clk); #1;
    if (rd_data === 8'h77)
        $display("PASS T5: address 1567 boundary");
    else
        $display("FAIL T5: addr 1567 got 0x%0h", rd_data);

    // EDGE 1: wr_en=0 should not overwrite
    buf_sel = 0;
    wr_en = 0;
    wr_addr = 10;
    wr_data = 8'h00;
    @(posedge clk); #1;
    buf_sel = 1;
    rd_addr = 10;
    @(posedge clk); #1;
    if (rd_data === 8'hAB)
        $display("PASS T6: wr_en=0 does not overwrite");
    else
        $display("FAIL T6: data changed without wr_en");

    // EDGE 2: reset clears rd_data
    // Hold reset active across a clock edge so registered output resets
    rst_n = 0;
    @(posedge clk); #1;
    if (rd_data === 0)
        $display("PASS T7: reset clears rd_data");
    else
        $display("FAIL T7: rd_data=%0h after reset", rd_data);

    rst_n = 1;
    @(posedge clk); #1;

    $finish;
end
endmodule