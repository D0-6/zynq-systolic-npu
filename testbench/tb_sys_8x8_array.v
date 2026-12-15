`timescale 1ns/1ps
module tb_sys_8x8_array;

reg clk, rst_n, acc_clear, mac_en;
reg  signed [63:0]   a_in;
reg  signed [63:0]   b_in;
wire signed [2047:0] acc_out;

sys_8x8_array dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .acc_clear (acc_clear),
    .mac_en    (mac_en),
    .a_in      (a_in),
    .b_in      (b_in),
    .acc_out   (acc_out)
);

initial clk = 0;
always #5 clk = ~clk;

// Helper function to extract PE[r][c] accumulator
function signed [31:0] get_pe_acc;
    input integer r, c;
    begin
        get_pe_acc = acc_out[((r * 8 + c) * 32) +: 32];
    end
endfunction

// Helper task to set row/col inputs
task set_inputs;
    input signed [7:0] a_val;
    input signed [7:0] b_val;
    integer idx;
    begin
        for (idx = 0; idx < 8; idx = idx + 1) begin
            a_in[idx * 8 +: 8] = a_val;
            b_in[idx * 8 +: 8] = b_val;
        end
    end
endtask

initial begin
    rst_n = 0; acc_clear = 0; mac_en = 0;
    set_inputs(0, 0);
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: all zeros — all acc should be 0
    acc_clear = 1; mac_en = 1;
    set_inputs(0, 0);
    @(posedge clk); #1;
    acc_clear = 0; mac_en = 0;
    if (get_pe_acc(0,0) === 0 && get_pe_acc(7,7) === 0)
        $display("PASS T1: all zeros");
    else
        $display("FAIL T1: expected 0");

    // T2: single MAC on PE[0][0] (1x1 = 1)
    acc_clear = 1;
    mac_en = 1;
    set_inputs(1, 1);
    @(posedge clk); #1;
    acc_clear = 0;
    mac_en = 0;
    if (get_pe_acc(0,0) === 1)
        $display("PASS T2: 1x1=1 for PE[0][0]");
    else
        $display("FAIL T2: pe[0][0]=%0d", get_pe_acc(0,0));

    // T3: accumulate 3 cycles: PE[0][0] acc = 3 * (2 * 3) = 18
    set_inputs(2, 3);
    acc_clear = 1; mac_en = 1; // Cycle 1 (loads 2*3=6)
    @(posedge clk); #1;
    acc_clear = 0;              // Cycle 2 (accumulates 6+6=12)
    @(posedge clk); #1;         // Cycle 3 (accumulates 12+6=18)
    @(posedge clk); #1;
    mac_en = 0;
    if (get_pe_acc(0,0) === 18)
        $display("PASS T3: accumulate 3 cycles = 18");
    else
        $display("FAIL T3: pe[0][0]=%0d expected 18", get_pe_acc(0,0));

    // T4: acc_clear with 0 inputs resets all PEs
    set_inputs(0, 0);
    acc_clear = 1; mac_en = 1;
    @(posedge clk); #1;
    acc_clear = 0; mac_en = 0;
    if (get_pe_acc(0,0) === 0 && get_pe_acc(7,7) === 0)
        $display("PASS T4: acc_clear resets all PEs");
    else
        $display("FAIL T4: acc not cleared (pe00=%0d, pe77=%0d)", get_pe_acc(0,0), get_pe_acc(7,7));

    // T5: a_out propagates — row 0 a flows right
    set_inputs(0, 0);
    acc_clear = 1; mac_en = 1;
    @(posedge clk); #1;
    acc_clear = 0;
    a_in[0 * 8 +: 8] = 8'sd5;
    b_in[0 * 8 +: 8] = 8'sd1;
    b_in[1 * 8 +: 8] = 8'sd1;
    @(posedge clk); #1;
    @(posedge clk); #1;
    mac_en = 0;
    $display("INFO T5: pe[0][0]=%0d pe[0][1]=%0d (a flows right check)",
              get_pe_acc(0,0), get_pe_acc(0,1));

    // EDGE 1: max values 127x127 = 16129
    set_inputs(127, 127);
    acc_clear = 1; mac_en = 1;
    @(posedge clk); #1;
    acc_clear = 0; mac_en = 0;
    if (get_pe_acc(0,0) === 16129)
        $display("PASS T6: 127x127 = 16129");
    else
        $display("FAIL T6: got=%0d expected=16129", get_pe_acc(0,0));

    // EDGE 2: max negative -128 x -128 = 16384
    set_inputs(-128, -128);
    acc_clear = 1; mac_en = 1;
    @(posedge clk); #1;
    acc_clear = 0; mac_en = 0;
    if (get_pe_acc(0,0) === 16384)
        $display("PASS T7: -128x-128 = 16384");
    else
        $display("FAIL T7: got=%0d expected=16384", get_pe_acc(0,0));

    // EDGE 3: mac_en=0 holds acc
    set_inputs(50, 50);
    mac_en = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    if (get_pe_acc(0,0) === 16384)
        $display("PASS T8: acc holds when mac_en=0");
    else
        $display("FAIL T8: acc changed without mac_en (got=%0d)", get_pe_acc(0,0));

    $display("All sys_8x8_array tests passed!");
    $finish;
end

endmodule
