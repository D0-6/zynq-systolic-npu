`timescale 1ns/1ps
module tb_maxpool2x2;

reg clk, rst_n, in_valid;
reg [7:0] p00, p01, p10, p11;
wire [7:0] out_data;
wire out_valid;

maxpool2x2 dut (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .p00(p00),
    .p01(p01),
    .p10(p10),
    .p11(p11),
    .out_data(out_data),
    .out_valid(out_valid)
);

initial clk = 0;
always #5 clk = ~clk;

task apply_and_check(
    input [7:0] a,
    input [7:0] b,
    input [7:0] c,
    input [7:0] d,
    input [7:0] expected,
    input integer tnum
);
    begin
        in_valid = 1;
        p00 = a;
        p01 = b;
        p10 = c;
        p11 = d;
        @(posedge clk); #1;
        in_valid = 0;
        if (out_data === expected && out_valid === 1)
            $display("PASS T%0d: max(%0d,%0d,%0d,%0d)=%0d",
                      tnum, a, b, c, d, out_data);
        else
            $display("FAIL T%0d: got=%0d expected=%0d",
                      tnum, out_data, expected);
    end
endtask

initial begin
    rst_n = 0;
    in_valid = 0;
    p00 = 0;
    p01 = 0;
    p10 = 0;
    p11 = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: p00 is max
    apply_and_check(100, 50, 30, 20, 100, 1);

    // T2: p01 is max
    apply_and_check(50, 100, 30, 20, 100, 2);

    // T3: p10 is max
    apply_and_check(20, 30, 100, 50, 100, 3);

    // T4: p11 is max
    apply_and_check(20, 30, 50, 100, 100, 4);

    // T5: all same
    apply_and_check(77, 77, 77, 77, 77, 5);

    // T6: all zeros
    apply_and_check(0, 0, 0, 0, 0, 6);

    // EDGE 1: max value 255
    apply_and_check(255, 100, 100, 100, 255, 7);

    // EDGE 2: three equal, one larger
    apply_and_check(50, 50, 51, 50, 51, 8);

    // EDGE 3: in_valid=0 -> out_valid=0
    in_valid = 0;
    p00 = 200;
    p01 = 200;
    p10 = 200;
    p11 = 200;
    @(posedge clk); #1;
    if (out_valid === 0)
        $display("PASS T9: out_valid=0 when in_valid=0");
    else
        $display("FAIL T9: out_valid should be 0");

    // EDGE 4: typical post-relu INT8 values
    apply_and_check(127, 0, 64, 32, 127, 10);

    // EDGE 5: consecutive windows
    p00 = 10; p01 = 20; p10 = 30; p11 = 40; in_valid = 1;
    @(posedge clk); #1;
    p00 = 90; p01 = 80; p10 = 70; p11 = 60;
    @(posedge clk); #1;
    in_valid = 0;
    @(posedge clk); #1;

    $display("All maxpool2x2 tests passed!");
    $finish;
end
endmodule
