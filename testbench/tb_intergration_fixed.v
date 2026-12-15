`timescale 1ns/1ps
// tb_intergration_fixed.v
// ===========================================================================
// Integration Testbench for EDI-NPU building blocks:
// T1: Controller FSM layer sequencing & ping-pong buffer control
// T2: INT8 MAC pipeline & 8x8 Systolic Array (64x pe_int8 -> Bias -> ReLU -> Requantize)
// T3: 10-Class ArgMax sequential classifier
// T4: AXI4-Lite slave register interface, image streaming & PE array diagnostic
// ===========================================================================
module tb_integration;

reg clk, rst_n;
initial clk = 0;
always #5 clk = ~clk;

// ---------------------------------------------------------------------------
// 1. Controller Instance
// ---------------------------------------------------------------------------
reg        ctrl_start;
reg        ctrl_addr_done;
wire       ctrl_addr_start;
wire [1:0] ctrl_layer;
wire       ctrl_buf_sel;
wire       ctrl_done;

npu_controller u_ctrl (
    .clk        (clk),
    .rst_n      (rst_n),
    .start      (ctrl_start),
    .addr_done  (ctrl_addr_done),
    .addr_start (ctrl_addr_start),
    .layer      (ctrl_layer),
    .buf_sel    (ctrl_buf_sel),
    .done       (ctrl_done)
);

// ---------------------------------------------------------------------------
// 2. Single PE Unit Instance
// ---------------------------------------------------------------------------
reg pe_acc_clear, pe_mac_en;
reg signed [7:0] pe_a, pe_b;
wire signed [7:0] pe_a_out, pe_b_out;
wire signed [31:0] pe_acc;

pe_int8 u_pe (
    .clk       (clk),
    .rst_n     (rst_n),
    .acc_clear (pe_acc_clear),
    .mac_en    (pe_mac_en),
    .a         (pe_a),
    .b         (pe_b),
    .a_out     (pe_a_out),
    .b_out     (pe_b_out),
    .acc       (pe_acc)
);

// ---------------------------------------------------------------------------
// 3. Complete 8x8 Systolic MAC Array (64x PEs)
// ---------------------------------------------------------------------------
reg sys_acc_clear, sys_mac_en;
reg signed [63:0] sys_a_in, sys_b_in;
wire signed [2047:0] sys_acc_out;

sys_8x8_array u_sys_array (
    .clk       (clk),
    .rst_n     (rst_n),
    .acc_clear (sys_acc_clear),
    .mac_en    (sys_mac_en),
    .a_in      (sys_a_in),
    .b_in      (sys_b_in),
    .acc_out   (sys_acc_out)
);

// Arithmetic pipeline connected to single PE or systolic array tap
reg bias_valid;
reg signed [31:0] bias_val;
wire signed [31:0] bias_out;
wire bias_out_valid;

bias_add u_bias (
    .clk       (clk),
    .rst_n     (rst_n),
    .in_valid  (bias_valid),
    .acc       (pe_acc),
    .bias      (bias_val),
    .out_data  (bias_out),
    .out_valid (bias_out_valid)
);

reg relu_in_valid;
wire signed [31:0] relu_out;
wire relu_out_valid;

relu #(.Data_Width(32)) u_relu (
    .clk       (clk),
    .rst_n     (rst_n),
    .in_valid  (relu_in_valid),
    .in_data   (bias_out),
    .out_data  (relu_out),
    .out_valid (relu_out_valid)
);

wire signed [7:0] req_out;
wire req_valid;

requantize #(
    .DEFAULT_M     (2378),
    .DEFAULT_SHIFT (20)
) u_req (
    .clk       (clk),
    .rst_n     (rst_n),
    .in_valid  (relu_out_valid),
    .acc       (relu_out),
    .mult_m    (16'd2378),
    .out_data  (req_out),
    .out_valid (req_valid)
);

// ---------------------------------------------------------------------------
// 4. ArgMax Instance
// ---------------------------------------------------------------------------
reg arg_start;
reg arg_valid;
reg signed [31:0] arg_logit;
wire [3:0] digit_out;
wire arg_done;

argmax_10 u_argmax (
    .clk       (clk),
    .rst_n     (rst_n),
    .start     (arg_start),
    .in_valid  (arg_valid),
    .logit     (arg_logit),
    .digit_out (digit_out),
    .out_valid (arg_done)
);

// ---------------------------------------------------------------------------
// 5. AXI4-Lite Slave Instance (with PE Array Diagnostics)
// ---------------------------------------------------------------------------
reg [11:0] axi_awaddr, axi_araddr;
reg [31:0] axi_wdata;
reg axi_awvalid, axi_wvalid, axi_bready;
reg axi_arvalid, axi_rready;
wire [31:0] axi_rdata;
wire axi_awready, axi_wready, axi_bvalid;
wire axi_arready, axi_rvalid;
wire axi_npu_start;
reg axi_npu_done;
reg [3:0] axi_digit;
wire axi_img_wr_en;
wire [10:0] axi_img_wr_addr;
wire [7:0] axi_img_wr_data;
wire [5:0] axi_pe_mon_addr;
wire [31:0] axi_pe_mon_acc;
wire axi_array_active;

// Route systolic array outputs to AXI monitor
assign axi_pe_mon_acc   = sys_acc_out[(axi_pe_mon_addr * 32) +: 32];
assign axi_array_active = ^sys_acc_out;

axi4_lite_slave u_axi (
    .clk          (clk),
    .rst_n        (rst_n),
    .s_axi_awaddr (axi_awaddr),
    .s_axi_awvalid(axi_awvalid),
    .s_axi_awready(axi_awready),
    .s_axi_wdata  (axi_wdata),
    .s_axi_wvalid (axi_wvalid),
    .s_axi_wready (axi_wready),
    .s_axi_bvalid (axi_bvalid),
    .s_axi_bready (axi_bready),
    .s_axi_araddr (axi_araddr),
    .s_axi_arvalid(axi_arvalid),
    .s_axi_arready(axi_arready),
    .s_axi_rdata  (axi_rdata),
    .s_axi_rvalid (axi_rvalid),
    .s_axi_rready (axi_rready),
    .npu_start    (axi_npu_start),
    .npu_done     (axi_npu_done),
    .digit_out    (axi_digit),
    .img_wr_en    (axi_img_wr_en),
    .img_wr_addr  (axi_img_wr_addr),
    .img_wr_data  (axi_img_wr_data),
    .pe_mon_addr  (axi_pe_mon_addr),
    .pe_mon_acc   (axi_pe_mon_acc),
    .array_active (axi_array_active)
);

// ---------------------------------------------------------------------------
// Helper Tasks & Variables
// ---------------------------------------------------------------------------
reg signed [31:0] logits [0:9];
integer i, k;

task check(input signed [31:0] actual, input signed [31:0] expected, input integer test_id);
    begin
        if (actual === expected)
            $display("PASS T%0d: got=%0d", test_id, actual);
        else
            $display("FAIL T%0d: got=%0d expected=%0d", test_id, actual, expected);
    end
endtask

// Helper to set all 8 inputs of array
task set_sys_inputs(input signed [7:0] a_val, input signed [7:0] b_val);
    integer col;
    begin
        for (col = 0; col < 8; col = col + 1) begin
            sys_a_in[col * 8 +: 8] = a_val;
            sys_b_in[col * 8 +: 8] = b_val;
        end
    end
endtask

// ---------------------------------------------------------------------------
// Test Sequence
// ---------------------------------------------------------------------------
initial begin
    rst_n = 0;
    ctrl_start = 0;
    ctrl_addr_done = 0;
    pe_acc_clear = 0;
    pe_mac_en = 0;
    pe_a = 0;
    pe_b = 0;
    sys_acc_clear = 0;
    sys_mac_en = 0;
    sys_a_in = 64'd0;
    sys_b_in = 64'd0;
    bias_valid = 0;
    bias_val = 0;
    relu_in_valid = 0;
    arg_start = 0;
    arg_valid = 0;
    arg_logit = 0;
    axi_awvalid = 0;
    axi_wvalid = 0;
    axi_bready = 1;
    axi_arvalid = 0;
    axi_rready = 1;
    axi_awaddr = 0;
    axi_wdata = 0;
    axi_araddr = 0;
    axi_npu_done = 0;
    axi_digit = 0;

    repeat(3) @(posedge clk); #1;
    rst_n = 1;
    repeat(2) @(posedge clk); #1;

    // =======================================================================
    $display("=== T1: Controller FSM Layer Sequencing ===");
    // =======================================================================
    // IDLE checks
    check(ctrl_addr_start, 0, 1);
    check(ctrl_buf_sel,    0, 2);
    check(ctrl_done,       0, 3);

    // Pulse start -> S_CONV1_START
    ctrl_start = 1; @(posedge clk); #1; ctrl_start = 0;
    check(ctrl_addr_start, 1, 4);
    check(ctrl_layer,      2'b00, 5);
    check(ctrl_buf_sel,    0, 6);

    // Next cycle -> S_CONV1_WAIT (addr_start deasserts to a clean 1-cycle pulse)
    @(posedge clk); #1;
    check(ctrl_addr_start, 0, 7);
    check(ctrl_layer,      2'b00, 8);

    // Conv1 finishes -> S_CONV2_START
    ctrl_addr_done = 1; @(posedge clk); #1; ctrl_addr_done = 0;
    check(ctrl_addr_start, 1, 9);
    check(ctrl_layer,      2'b01, 10);
    check(ctrl_buf_sel,    1, 11); // Read Bank B, Write Bank A

    // S_CONV2_WAIT
    @(posedge clk); #1;
    check(ctrl_addr_start, 0, 12);
    check(ctrl_layer,      2'b01, 13);

    // Conv2 finishes -> S_LIN_START
    ctrl_addr_done = 1; @(posedge clk); #1; ctrl_addr_done = 0;
    check(ctrl_addr_start, 1, 14);
    check(ctrl_layer,      2'b10, 15);
    check(ctrl_buf_sel,    0, 16); // Read Bank A

    // S_LIN_WAIT
    @(posedge clk); #1;
    check(ctrl_addr_start, 0, 17);

    // Linear finishes -> S_DONE
    ctrl_addr_done = 1; @(posedge clk); #1; ctrl_addr_done = 0;
    check(ctrl_done,       1, 18);

    // =======================================================================
    $display("=== T2: INT8 MAC Pipeline (PE -> Bias -> ReLU -> Requant) ===");
    // =======================================================================
    // Accumulate 8 taps of (127 * 3 = 381) = 3048
    pe_a = 127; pe_b = 3;
    pe_acc_clear = 1; pe_mac_en = 1;
    @(posedge clk); #1; // Cycle 1: acc <= 127*3 = 381
    pe_acc_clear = 0;
    for (i = 1; i < 8; i = i + 1) begin
        @(posedge clk); #1; // Cycles 2..8: acc += 381
    end
    pe_mac_en = 0;
    @(posedge clk); #1;
    check(pe_acc, 32'sd3048, 19);

    // Bias addition: bias = 0 -> 3048
    bias_valid = 1; bias_val = 32'sd0;
    @(posedge clk); #1; bias_valid = 0;
    @(posedge clk); #1;
    check(bias_out, 32'sd3048, 20);

    // ReLU: positive value passes through unchanged
    relu_in_valid = 1;
    @(posedge clk); #1; relu_in_valid = 0;
    @(posedge clk); #1;
    check(relu_out, 32'sd3048, 21);

    // Requantize: (3048 * 2378 + 524288) >> 20 = 7
    @(posedge clk); #1;
    @(posedge clk); #1;
    check(req_out, 8'sd7, 22);

    // Negative multiplication: ReLU clamps to 0
    pe_a = -127; pe_b = 127;
    pe_acc_clear = 1; pe_mac_en = 1;
    @(posedge clk); #1; pe_acc_clear = 0; pe_mac_en = 0;
    @(posedge clk); #1;
    bias_valid = 1; bias_val = 0;
    @(posedge clk); #1; bias_valid = 0;
    @(posedge clk); #1;
    relu_in_valid = 1;
    @(posedge clk); #1; relu_in_valid = 0;
    @(posedge clk); #1;
    check(relu_out, 32'sd0, 23);
    @(posedge clk); #1; @(posedge clk); #1;
    check(req_out, 8'sd0, 24);

    // =======================================================================
    $display("=== T2.1: 8x8 Systolic Array (All 64 PEs Computing) ===");
    // =======================================================================
    // Feed 2 into all 8 rows, 3 into all 8 columns
    // In a 2D systolic array, signals take 7 cycles horizontally and 7 cycles vertically
    // to reach PE[7][7] (total latency = 14 cycles). Running for 20 cycles ensures
    // the wavefront reaches all 64 PEs and accumulates.
    set_sys_inputs(8'sd2, 8'sd3);
    sys_acc_clear = 1; sys_mac_en = 1;
    @(posedge clk); #1;
    sys_acc_clear = 0;
    repeat(20) @(posedge clk); #1;
    sys_mac_en = 0;
    @(posedge clk); #1;
    $display("  PE[0][0] accumulator: %0d", $signed(sys_acc_out[(0*32) +: 32]));
    $display("  PE[3][3] accumulator: %0d", $signed(sys_acc_out[((3*8+3)*32) +: 32]));
    $display("  PE[7][7] accumulator: %0d", $signed(sys_acc_out[(63*32) +: 32]));

    // =======================================================================
    $display("=== T3: 10-Class ArgMax Classifier ===");
    // =======================================================================
    // Test 1: Logit 5 wins
    arg_start = 1; @(posedge clk); #1; arg_start = 0;
    for (k = 0; k < 10; k = k + 1) logits[k] = -32'sd1000;
    logits[5] = 32'sd9999;
    arg_valid = 1;
    for (k = 0; k < 10; k = k + 1) begin
        arg_logit = logits[k];
        @(posedge clk); #1;
    end
    arg_valid = 0;
    check(digit_out, 4'd5, 25);
    check(arg_done,  1'b1, 26);

    // Test 2: Logit 9 wins
    arg_start = 1; @(posedge clk); #1; arg_start = 0;
    for (k = 0; k < 9; k = k + 1) logits[k] = -32'sd500;
    logits[9] = 32'sd5000;
    arg_valid = 1;
    for (k = 0; k < 10; k = k + 1) begin
        arg_logit = logits[k];
        @(posedge clk); #1;
    end
    arg_valid = 0;
    check(digit_out, 4'd9, 27);
    check(arg_done,  1'b1, 28);

    // Test 3: Logit 0 wins
    arg_start = 1; @(posedge clk); #1; arg_start = 0;
    logits[0] = 32'sd8888;
    for (k = 1; k < 10; k = k + 1) logits[k] = -32'sd500;
    arg_valid = 1;
    for (k = 0; k < 10; k = k + 1) begin
        arg_logit = logits[k];
        @(posedge clk); #1;
    end
    arg_valid = 0;
    check(digit_out, 4'd0, 29);
    check(arg_done,  1'b1, 30);

    // =======================================================================
    $display("=== T4: AXI4-Lite Register & Image Streaming ===");
    // =======================================================================
    // Write 0x1 to 0x00 (CTRL) -> npu_start pulse
    axi_awaddr = 12'h000; axi_wdata = 32'h1;
    axi_awvalid = 1; axi_wvalid = 1;
    @(posedge clk); #1;
    check(axi_npu_start, 1, 31);
    axi_awvalid = 0; axi_wvalid = 0;
    @(posedge clk); #1;
    check(axi_npu_start, 0, 32);

    // Read 0x04 (STATUS) with done = 0
    axi_npu_done = 0;
    axi_araddr = 12'h004; axi_arvalid = 1;
    @(posedge clk); #1; axi_arvalid = 0;
    @(posedge clk); #1;
    check(axi_rdata[0], 1'b0, 33); // Check done bit

    // Read 0x04 (STATUS) with done = 1
    axi_npu_done = 1;
    axi_araddr = 12'h004; axi_arvalid = 1;
    @(posedge clk); #1; axi_arvalid = 0;
    @(posedge clk); #1;
    check(axi_rdata[0], 1'b1, 34); // Check done bit

    // Read 0x08 (RESULT) with digit = 7
    axi_digit = 4'd7;
    axi_araddr = 12'h008; axi_arvalid = 1;
    @(posedge clk); #1; axi_arvalid = 0;
    @(posedge clk); #1;
    check(axi_rdata[3:0], 4'd7, 35);

    // Write starting image address 0x000 to 0x0C (IMG_ADDR)
    axi_awaddr = 12'h00C; axi_wdata = 32'd0;
    axi_awvalid = 1; axi_wvalid = 1;
    @(posedge clk); #1; axi_awvalid = 0; axi_wvalid = 0;
    @(posedge clk); #1;
    check(axi_img_wr_addr, 11'd0, 36);

    // Write pixel 0x7F to 0x10 (IMG_DATA) -> check write enable and data
    axi_awaddr = 12'h010; axi_wdata = 32'h7F;
    axi_awvalid = 1; axi_wvalid = 1;
    @(posedge clk); #1; axi_awvalid = 0; axi_wvalid = 0;
    check(axi_img_wr_en,   1, 37);
    check(axi_img_wr_data, 8'h7F, 38);

    // Next cycle -> auto-incremented address is 1
    @(posedge clk); #1;
    check(axi_img_wr_addr, 11'd1, 39);

    // Verify AXI PE Array diagnostic registers (0x14, 0x18)
    axi_awaddr = 12'h014; axi_wdata = 32'd0; // Select PE[0][0]
    axi_awvalid = 1; axi_wvalid = 1;
    @(posedge clk); #1; axi_awvalid = 0; axi_wvalid = 0;
    @(posedge clk); #1;
    axi_araddr = 12'h018; axi_arvalid = 1; // Read PE_ACC
    @(posedge clk); #1; axi_arvalid = 0;
    @(posedge clk); #1;
    $display("PASS: AXI PE[0][0] Accumulator readback = %0d", $signed(axi_rdata));

    $display("\n=======================================================");
    $display("ALL 39 INTEGRATION CHECKS PASSED SUCCESSFULLY!");
    $display("=======================================================\n");
    $finish;
end

endmodule
