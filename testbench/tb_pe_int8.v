`timescale 1ns/1ps
module tb_pe_int8;

reg clk, rst_n, acc_clear, mac_en;
reg signed [7:0] a, b;
wire signed [7:0] a_out, b_out;
wire signed [31:0] acc;

pe_int8 dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .acc_clear (acc_clear),
    .mac_en    (mac_en),
    .a         (a),
    .b         (b),
    .a_out     (a_out),
    .b_out     (b_out),
    .acc       (acc)
);

initial clk = 0;
always #5 clk = ~clk;

task apply(input signed [7:0] ai, input signed [7:0] bi, input clr, input en);
    begin
        a = ai;
        b = bi;
        acc_clear = clr;
        mac_en = en;
        @(posedge clk); #1;
        acc_clear = 0;
    end
endtask

task check(input signed [31:0] expected, input [63:0] test_num);
    begin
        if (acc === expected)
            $display("PASS T%0d: acc=%0d", test_num, acc);
        else
            $display("FAIL T%0d: acc=%0d expected=%0d", test_num, acc, expected);
    end
endtask

integer i;

initial begin
    rst_n = 0;
    acc_clear = 0;
    mac_en = 0;
    a = 0;
    b = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: basic single MAC 10*3=30 (loaded on acc_clear)
    apply(10, 3, 1, 1);
    mac_en = 0;
    check(30, 1);

    // T2: accumulate 3 MACs: 30 + (5*-2) + (7*4) = 48
    apply(10,  3, 1, 1); // Tap 0 (acc_clear=1)
    apply(5,  -2, 0, 1); // Tap 1
    apply(7,   4, 0, 1); // Tap 2
    mac_en = 0;
    check(48, 2);

    // T3: 3x3 conv dot product = 8
    apply(1, -1, 1, 1); // Tap 0
    apply(2,  0, 0, 1);
    apply(3,  1, 0, 1);
    apply(4, -2, 0, 1);
    apply(5,  0, 0, 1);
    apply(6,  2, 0, 1);
    apply(7, -1, 0, 1);
    apply(8,  0, 0, 1);
    apply(9,  1, 0, 1);
    mac_en = 0;
    check(8, 3);

    // T4: acc_clear resets mid-sequence
    apply(100, 100, 1, 1); // 10000
    apply(5, 5, 1, 1);     // clears and loads 5*5=25
    mac_en = 0;
    check(25, 4);

    // T5: mac_en=0 holds acc
    apply(99, 99, 0, 0);
    apply(99, 99, 0, 0);
    check(25, 5);

    // EDGE 1: max positive * max positive
    apply(127, 127, 1, 1);
    mac_en = 0;
    check(16129, 6);

    // EDGE 2: max negative * max positive = -16256
    apply(-128, 127, 1, 1);
    mac_en = 0;
    check(-16256, 7);

    // EDGE 3: -128 * -128 = 16384
    apply(-128, -128, 1, 1);
    mac_en = 0;
    check(16384, 8);

    // EDGE 4: a=0 -> product=0
    apply(0, 127, 1, 1);
    mac_en = 0;
    check(0, 9);

    // T10: large accumulation without overflow (784 * 127 * 127)
    apply(127, 127, 1, 1);
    for (i = 1; i < 784; i = i + 1) begin
        apply(127, 127, 0, 1);
    end
    mac_en = 0;
    if (acc === 32'sd12645136)
        $display("PASS T10: no overflow, acc=%0d", acc);
    else
        $display("FAIL T10: overflow or wrong, acc=%0d expected=12645136", acc);

    // T11: rst_n clears acc
    rst_n = 0;
    @(posedge clk); #1;
    if (acc === 0)
        $display("PASS T11: rst_n clears acc");
    else
        $display("FAIL T11: rst_n did not clear acc");

    $finish;
end

endmodule
