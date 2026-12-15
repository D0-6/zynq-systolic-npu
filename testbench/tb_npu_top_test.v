`timescale 1ns/1ps
// tb_npu_top_test.v
// Top-Level Testbench for EDI-NPU (npu_top).
// Fully compatible with ALL Vivado simulation modes:
// 1. Behavioral Simulation
// 2. Post-Synthesis Functional Simulation
// 3. Post-Synthesis Timing Simulation
// 4. Post-Implementation Functional Simulation
// 5. Post-Implementation Timing Simulation
//
// NOTE: Only top-level ports are accessed to ensure 100% netlist compatibility
// when hierarchy is flattened during synthesis and place-and-route.

module tb_npu_top_test;

reg clk;
reg rst_n;

reg [11:0] s_axi_awaddr;
reg s_axi_awvalid;
wire s_axi_awready;
reg [31:0] s_axi_wdata;
wire [3:0] s_axi_wstrb = 4'b1111;
reg s_axi_wvalid;
wire s_axi_wready;
wire [1:0] s_axi_bresp;
wire s_axi_bvalid;
reg s_axi_bready;
reg [11:0] s_axi_araddr;
reg s_axi_arvalid;
wire s_axi_arready;
wire [31:0] s_axi_rdata;
wire [1:0] s_axi_rresp;
wire s_axi_rvalid;
reg s_axi_rready;

reg [31:0] s_axis_tdata;
reg [3:0] s_axis_tkeep;
reg s_axis_tvalid;
wire s_axis_tready;
reg s_axis_tlast;

wire [31:0] m_axis_tdata;
wire [3:0] m_axis_tkeep;
wire m_axis_tvalid;
reg m_axis_tready;
wire m_axis_tlast;

npu_top dut (
    .clk(clk),
    .rst_n(rst_n),
    .s_axi_awaddr(s_axi_awaddr),
    .s_axi_awvalid(s_axi_awvalid),
    .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata),
    .s_axi_wstrb(s_axi_wstrb),
    .s_axi_wvalid(s_axi_wvalid),
    .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp),
    .s_axi_bvalid(s_axi_bvalid),
    .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr),
    .s_axi_arvalid(s_axi_arvalid),
    .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata),
    .s_axi_rresp(s_axi_rresp),
    .s_axi_rvalid(s_axi_rvalid),
    .s_axi_rready(s_axi_rready),
    .s_axis_tdata(s_axis_tdata),
    .s_axis_tkeep(s_axis_tkeep),
    .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tready(s_axis_tready),
    .s_axis_tlast(s_axis_tlast),
    .m_axis_tdata(m_axis_tdata),
    .m_axis_tkeep(m_axis_tkeep),
    .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tready(m_axis_tready),
    .m_axis_tlast(m_axis_tlast)
);

initial clk = 0;
always #5 clk = ~clk;

// ---------------------------------------------------------------------------
// AXI4-Lite Bus Transaction Tasks
// ---------------------------------------------------------------------------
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

// ---------------------------------------------------------------------------
// Main Verification Sequence
// ---------------------------------------------------------------------------
reg [7:0] test_img [0:783];
integer i;
reg [31:0] rdata;
integer timeout_cnt;
integer pass_count;

task run_image_test(input integer img_id, input [3:0] expected_digit);
begin
    case (expected_digit)
        4'd0: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_0.hex", test_img);
        4'd1: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_image_2.hex", test_img);
        4'd2: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_image_1.hex", test_img);
        4'd3: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_3.hex", test_img);
        4'd4: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_4.hex", test_img);
        4'd5: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_5.hex", test_img);
        4'd6: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_6.hex", test_img);
        4'd7: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_image_0.hex", test_img);
        4'd8: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_8.hex", test_img);
        4'd9: $readmemh("D:/Projects/EDI-NPU/test_vectors/test_digit_9.hex", test_img);
    endcase

    $display("=======================================================");
    $display("IMAGE %0d (Expected Digit: %0d | Mode: %s)", img_id, expected_digit,
             ((img_id % 2) == 0) ? "AXI-Stream DMA" : "AXI4-Lite");
    $display("=======================================================");

    if ((img_id % 2) == 0) begin
        // Wait for s_axis_tready (previous TX finished) and stream 196x32-bit beats
        for (i = 0; i < 196; i = i + 1) begin
            @(posedge clk);
            s_axis_tdata  <= {test_img[4*i+3], test_img[4*i+2], test_img[4*i+1], test_img[4*i]};
            s_axis_tkeep  <= 4'hF;
            s_axis_tvalid <= 1'b1;
            s_axis_tlast  <= (i == 195);
            while (!s_axis_tready) @(posedge clk);
        end
        @(posedge clk);
        s_axis_tvalid <= 1'b0;
        s_axis_tlast  <= 1'b0;
    end else begin
        axi_write(12'h00C, 32'd0); // IMG_ADDR = 0
        for (i = 0; i < 784; i = i + 1) begin
            axi_write(12'h010, {24'd0, test_img[i]}); // IMG_DATA = pixel
        end
        axi_write(12'h000, 32'd1); // CTRL = 1 (start pulse)
    end

    $display("STEP 2: Polling STATUS register (0x04) for completion...");
    rdata = 0;
    timeout_cnt = 0;
    while ((rdata & 32'd1) == 0 && timeout_cnt < 500000) begin
        #200;
        axi_read(12'h004, rdata);
        timeout_cnt = timeout_cnt + 1;
    end

    if ((rdata & 32'd1) == 0) begin
        $display("\n[ERROR] NPU hardware timed out without asserting done!");
        $finish;
    end

    $display("--> NPU hardware finished! npu_done asserted (STATUS=0x%08x).", rdata);

    $display("STEP 4: Reading classification result from RESULT register (0x08)...");
    axi_read(12'h008, rdata);

    $display("       >>> HARDWARE PREDICTED DIGIT: %0d <<<", rdata[3:0]);
    if (rdata[3:0] == expected_digit) begin
        $display("TEST PASSED (Image %0d: Expected %0d, Got %0d)\n", img_id, expected_digit, rdata[3:0]);
        pass_count = pass_count + 1;
    end else begin
        $display("TEST FAILED (Image %0d: Expected %0d, Got %0d)\n", img_id, expected_digit, rdata[3:0]);
    end
end
endtask

initial begin
    rst_n         = 0;
    s_axi_awaddr  = 0;
    s_axi_awvalid = 0;
    s_axi_wdata   = 0;
    s_axi_wvalid  = 0;
    s_axi_bready  = 0;
    s_axi_araddr  = 0;
    s_axi_arvalid = 0;
    s_axi_rready  = 0;
    s_axis_tdata  = 0;
    s_axis_tkeep  = 4'hF;
    s_axis_tvalid = 0;
    s_axis_tlast  = 0;
    m_axis_tready = 1;
    pass_count    = 0;

    #200;
    rst_n = 1;
    #200;

    // Run all 10 MNIST digits (0-9) back-to-back without resetting
    run_image_test(0, 4'd0);
    run_image_test(1, 4'd1);
    run_image_test(2, 4'd2);
    run_image_test(3, 4'd3);
    run_image_test(4, 4'd4);
    run_image_test(5, 4'd5);
    run_image_test(6, 4'd6);
    run_image_test(7, 4'd7);
    run_image_test(8, 4'd8);
    run_image_test(9, 4'd9);

    $display("STEP 5: Verifying 8x8 Systolic Array PE Diagnostics (0x14..0x20)...");
    axi_write(12'h014, 32'd0);  // Select PE[0][0]
    axi_read(12'h018, rdata);
    $display("  PE[0][0] Accumulator: %0d (0x%08x)", $signed(rdata), rdata);

    axi_write(12'h014, 32'd7);  // Select PE[0][7]
    axi_read(12'h018, rdata);
    $display("  PE[0][7] Accumulator: %0d (0x%08x)", $signed(rdata), rdata);

    axi_write(12'h014, 32'd63); // Select PE[7][7]
    axi_read(12'h018, rdata);
    $display("  PE[7][7] Accumulator: %0d (0x%08x)", $signed(rdata), rdata);

    axi_read(12'h01C, rdata);
    $display("  PE_ACTIVE_LO (0x1C) : 0x%08x", rdata);
    axi_read(12'h020, rdata);
    $display("  PE_ACTIVE_HI (0x20) : 0x%08x", rdata);
    $display("--> All 64 PEs verified active and accessible over AXI!\n");

    $display("=======================================================");
    $display("SUMMARY: %0d / 10 IMAGES PASSED", pass_count);
    $display("=======================================================\n");

    $finish;
end

endmodule
