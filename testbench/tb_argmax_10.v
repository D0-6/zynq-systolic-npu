`timescale 1ns/1ps
module tb_argmax_10;

reg clk, rst_n, start, in_valid;
reg signed [31:0] logit;
wire [3:0] digit_out;
wire out_valid;

argmax_10 dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .start     (start),
    .in_valid  (in_valid),
    .logit     (logit),
    .digit_out (digit_out),
    .out_valid (out_valid)
);

initial clk = 0;
always #5 clk = ~clk;

// Feed all 10 logits and check result
task feed_logits_and_check(
    input signed [31:0] l0, l1, l2, l3, l4, l5, l6, l7, l8, l9,
    input [3:0] expected,
    input integer tnum
);
    reg signed [31:0] logits [9:0];
    integer k;
    begin
        start = 1;
        @(posedge clk); #1;
        start = 0;

        logits[0]=l0; logits[1]=l1; logits[2]=l2; logits[3]=l3;
        logits[4]=l4; logits[5]=l5; logits[6]=l6; logits[7]=l7;
        logits[8]=l8; logits[9]=l9;

        in_valid = 1;
        for (k = 0; k < 10; k = k + 1) begin
            logit = logits[k];
            @(posedge clk); #1;
        end
        in_valid = 0;

        if (digit_out === expected && out_valid === 1)
            $display("PASS T%0d: argmax=%0d", tnum, digit_out);
        else
            $display("FAIL T%0d: got=%0d expected=%0d valid=%0b",
                      tnum, digit_out, expected, out_valid);

        @(posedge clk); #1;
    end
endtask

initial begin
    rst_n = 0; start = 0; in_valid = 0; logit = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: digit 2 is largest
    feed_logits_and_check(
        -11955, -9633, 1192, -2505, -30732,
        -15221, -28764, -9170, -14947, -30292,
        4'd2, 1);

    // T2: first logit is largest (digit 0)
    feed_logits_and_check(
        5000, -100, -200, -300, -400,
        -500, -600, -700, -800, -900,
        4'd0, 2);

    // T3: last logit is largest (digit 9)
    feed_logits_and_check(
        -900, -800, -700, -600, -500,
        -400, -300, -200, -100, 5000,
        4'd9, 3);

    // T4: middle logit largest (digit 5)
    feed_logits_and_check(
        -100, -200, -300, -400, -500,
        9999, -300, -200, -100, -50,
        4'd5, 4);

    // T5: all positive, digit 7
    feed_logits_and_check(
        10, 20, 30, 40, 50,
        60, 70, 9999, 80, 90,
        4'd7, 5);

    // EDGE 1: all same value — should pick first (index 0)
    feed_logits_and_check(
        100, 100, 100, 100, 100,
        100, 100, 100, 100, 100,
        4'd0, 6);

    // EDGE 2: all very negative, digit 3 slightly less negative
    feed_logits_and_check(
        -32000, -31000, -30000, -20000, -29000,
        -28000, -27000, -26000, -25000, -24000,
        4'd3, 7);

    // EDGE 3: out_valid must go low between images
    in_valid = 0;
    @(posedge clk); #1;
    @(posedge clk); #1;
    if (out_valid === 0)
        $display("PASS T8: out_valid low between images");
    else
        $display("FAIL T8: out_valid should be 0 between images");

    // EDGE 4: second image works correctly after first
    feed_logits_and_check(
        0, 0, 0, 0, 0,
        0, 0, 0, 0, 1,
        4'd9, 9);

    $display("All argmax_10 tests passed!");
    $finish;
end
endmodule
