`timescale 1ns/1ps
// tb_live_demo.v
// ===========================================================================
// Live VS Code / Faculty Demo Testbench for EDI-NPU (npu_top).
// Reads 784 INT8 pixels from D:/Projects/EDI-NPU/test_vectors/live_input.hex,
// streams them into the RTL over AXI4-Lite, runs full CNN inference,
// and prints the predicted digit and 8x8 systolic array PE diagnostics.
// ===========================================================================
module tb_live_demo;

reg clk;
reg rst_n;

// AXI4-Lite slave ports
reg  [11:0] s_axi_awaddr;
reg         s_axi_awvalid;
wire        s_axi_awready;
reg  [31:0] s_axi_wdata;
wire [3:0]  s_axi_wstrb = 4'b1111;
reg         s_axi_wvalid;
wire        s_axi_wready;
wire [1:0]  s_axi_bresp;
wire        s_axi_bvalid;
reg         s_axi_bready;
reg  [11:0] s_axi_araddr;
reg         s_axi_arvalid;
wire        s_axi_arready;
wire [31:0] s_axi_rdata;
wire [1:0]  s_axi_rresp;
wire        s_axi_rvalid;
reg         s_axi_rready;

npu_top dut (
    .clk          (clk),
    .rst_n        (rst_n),
    .s_axi_awaddr (s_axi_awaddr),
    .s_axi_awvalid(s_axi_awvalid),
    .s_axi_awready(s_axi_awready),
    .s_axi_wdata  (s_axi_wdata),
    .s_axi_wstrb  (s_axi_wstrb),
    .s_axi_wvalid (s_axi_wvalid),
    .s_axi_wready (s_axi_wready),
    .s_axi_bresp  (s_axi_bresp),
    .s_axi_bvalid (s_axi_bvalid),
    .s_axi_bready (s_axi_bready),
    .s_axi_araddr (s_axi_araddr),
    .s_axi_arvalid(s_axi_arvalid),
    .s_axi_arready(s_axi_arready),
    .s_axi_rdata  (s_axi_rdata),
    .s_axi_rresp  (s_axi_rresp),
    .s_axi_rvalid (s_axi_rvalid),
    .s_axi_rready (s_axi_rready)
);

// 50 MHz Clock (20 ns period)
initial clk = 0;
always #10 clk = ~clk;

task axi_write(input [11:0] addr, input [31:0] data);
begin
    @(posedge clk);
    s_axi_awaddr  <= addr;
    s_axi_awvalid <= 1'b1;
    s_axi_wdata   <= data;
    s_axi_wvalid  <= 1'b1;
    s_axi_bready  <= 1'b1;
    @(posedge clk);
    while (!s_axi_awready || !s_axi_wready) @(posedge clk);
    s_axi_awvalid <= 1'b0;
    s_axi_wvalid  <= 1'b0;
    while (!s_axi_bvalid) @(posedge clk);
    @(posedge clk);
    s_axi_bready  <= 1'b0;
end
endtask

task axi_read(input [11:0] addr, output [31:0] data);
begin
    @(posedge clk);
    s_axi_araddr  <= addr;
    s_axi_arvalid <= 1'b1;
    s_axi_rready  <= 1'b1;
    @(posedge clk);
    while (!s_axi_arready) @(posedge clk);
    s_axi_arvalid <= 1'b0;
    while (!s_axi_rvalid) @(posedge clk);
    data = s_axi_rdata;
    @(posedge clk);
    s_axi_rready  <= 1'b0;
end
endtask

reg [7:0] test_img [0:783];
integer i;
reg [31:0] rdata;
reg [31:0] status_val;
reg [31:0] pe00_acc, pe07_acc, pe77_acc;
integer timeout_cnt;

initial begin
    $readmemh("D:/Projects/EDI-NPU/test_vectors/live_input.hex", test_img);

    rst_n         = 0;
    s_axi_awaddr  = 0;
    s_axi_awvalid = 0;
    s_axi_wdata   = 0;
    s_axi_wvalid  = 0;
    s_axi_bready  = 0;
    s_axi_araddr  = 0;
    s_axi_arvalid = 0;
    s_axi_rready  = 0;

    #200;
    rst_n = 1;
    #200;

    // 1. Stream 784 pixels to Activation Buffer
    axi_write(12'h00C, 32'd0);
    for (i = 0; i < 784; i = i + 1) begin
        axi_write(12'h010, {24'd0, test_img[i]});
    end

    // 2. Start NPU Inference
    axi_write(12'h000, 32'd1);

    // 3. Poll STATUS (0x04)
    status_val = 0;
    timeout_cnt = 0;
    while ((status_val & 32'd1) == 0 && timeout_cnt < 500000) begin
        #200;
        axi_read(12'h004, status_val);
        timeout_cnt = timeout_cnt + 1;
    end

    if ((status_val & 32'd1) == 0) begin
        $display("LIVE_ERROR: TIMEOUT");
        $finish;
    end

    // 4. Read Predicted Digit (0x08)
    axi_read(12'h008, rdata);

    // 5. Read PE Array Diagnostics (0x14, 0x18)
    axi_write(12'h014, 32'd0);
    axi_read(12'h018, pe00_acc);
    axi_write(12'h014, 32'd7);
    axi_read(12'h018, pe07_acc);
    axi_write(12'h014, 32'd63);
    axi_read(12'h018, pe77_acc);

    $display("LIVE_STATUS=0x%08x", status_val);
    $display("LIVE_PREDICTION=%0d", rdata[3:0]);
    $display("LIVE_PE00=%0d", $signed(pe00_acc));
    $display("LIVE_PE07=%0d", $signed(pe07_acc));
    $display("LIVE_PE77=%0d", $signed(pe77_acc));
    $display("LIVE_SIM_TIME_NS=%0t", $time);

    $finish;
end

endmodule
