`timescale 1ns/1ps
module tb_relu;

reg clk, rst_n, in_valid;
reg signed [31:0] in_data;
wire out_valid;
wire signed [31:0] out_data;

relu #(.Data_Width(32)) dut (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .in_data(in_data),
    .out_data(out_data),
    .out_valid(out_valid)
);

initial clk = 0;
always #5 clk = ~clk;

task apply_and_check(
    input signed [31:0] din,
    input signed [31:0] expected,
    input integer tnum
);
    begin
        in_valid = 1;
        in_data = din;
        @(posedge clk); #1;
        in_valid = 0;
        if (out_data === expected && out_valid === 1)
            $display("PASS T%0d: relu(%0d)=%0d", tnum, din, out_data);
        else
            $display("FAIL T%0d: relu(%0d)=%0d expected=%0d",
                      tnum, din, out_data, expected);
    end
endtask

initial begin
    rst_n = 0;
    in_valid = 0;
    in_data = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: positive -> unchanged
    apply_and_check(100, 100, 1);

    // T2: negative -> zero
    apply_and_check(-50, 0, 2);

    // T3: zero -> zero
    apply_and_check(0, 0, 3);

    // T4: large positive
    apply_and_check(100000, 100000, 4);

    // T5: large negative
    apply_and_check(-100000, 0, 5);

    // EDGE 1: most positive INT32
    apply_and_check(32'h7FFFFFFF, 32'h7FFFFFFF, 6);

    // EDGE 2: most negative INT32 (-2147483648)
    apply_and_check(32'sh80000000, 0, 7);

    // EDGE 3: -1
    apply_and_check(-1, 0, 8);

    // EDGE 4: +1
    apply_and_check(1, 1, 9);

    // EDGE 5: in_valid=0 -> out_valid=0
    in_valid = 0;
    in_data = -999;
    @(posedge clk); #1;
    if (out_valid === 0)
        $display("PASS T10: out_valid=0 when in_valid=0");
    else
        $display("FAIL T10: out_valid should be 0");

    // EDGE 6: typical accumulator value
    apply_and_check(145161, 145161, 11);

    // EDGE 7: negative accumulator
    apply_and_check(-145161, 0, 12);

    $finish;
end
endmodule
