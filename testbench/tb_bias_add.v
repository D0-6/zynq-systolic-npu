`timescale 1ns/1ps
module tb_bias_add;

reg clk, rst_n, in_valid;
reg signed [31:0] acc, bias;
wire signed [31:0] out_data;
wire out_valid;

bias_add dut (
    .clk(clk),
    .rst_n(rst_n),
    .in_valid(in_valid),
    .acc(acc),
    .bias(bias),
    .out_data(out_data),
    .out_valid(out_valid)
);

initial clk = 0;
always #5 clk = ~clk;

task apply_and_check(
    input signed [31:0] a,
    input signed [31:0] b,
    input signed [31:0] expected,
    input integer tnum
);
    begin
        in_valid = 1;
        acc = a;
        bias = b;
        @(posedge clk); #1;
        in_valid = 0;
        if (out_data === expected && out_valid === 1)
            $display("PASS T%0d: %0d+%0d=%0d", tnum, a, b, out_data);
        else
            $display("FAIL T%0d: got=%0d valid=%0b expected=%0d",
                      tnum, out_data, out_valid, expected);
    end
endtask

initial begin
    rst_n = 0;
    in_valid = 0;
    acc = 0;
    bias = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: positive + positive
    apply_and_check(100, 50, 150, 1);

    // T2: positive + negative
    apply_and_check(100, -30, 70, 2);

    // T3: negative + positive
    apply_and_check(-50, 20, -30, 3);

    // T4: negative + negative
    apply_and_check(-100, -200, -300, 4);

    // T5: zero + zero
    apply_and_check(0, 0, 0, 5);

    // T6: zero + bias
    apply_and_check(0, 9999, 9999, 6);

    // T7: acc + zero bias
    apply_and_check(12345, 0, 12345, 7);

    // EDGE 1: large positive values
    apply_and_check(1000000, 2000000, 3000000, 8);

    // EDGE 2: large negative
    apply_and_check(-1000000, -2000000, -3000000, 9);

    // EDGE 3: in_valid=0 — out_valid must be 0
    in_valid = 0;
    acc = 999;
    bias = 999;
    @(posedge clk); #1;
    if (out_valid === 0)
        $display("PASS T10: out_valid=0 when in_valid=0");
    else
        $display("FAIL T10: out_valid should be 0");

    // EDGE 4: rst_n mid operation
    in_valid = 1; acc = 500; bias = 500;
    @(posedge clk); #1;
    in_valid = 0; acc = 0; bias = 0;
    rst_n = 0;
    @(posedge clk); #1;
    if (out_data === 0 && out_valid === 0)
        $display("PASS T11: reset clears outputs");
    else begin
        // If synchronous reset requires checking while or right after deasserting
        rst_n = 1;
        @(posedge clk); #1;
        if (out_data === 0 && out_valid === 0)
            $display("PASS T11: reset clears outputs");
        else
            $display("FAIL T11: reset did not clear outputs");
    end
    $finish;
end
endmodule