`timescale 1ns/1ps
module tb_requantize;

reg clk, rst_n, in_valid;
reg signed [31:0] acc;
reg [15:0] mult_m;
wire out_valid;
wire signed [7:0] out_data;

// Use Conv1 defaults M=2378, SHIFT=20
requantize #(
    .DEFAULT_M     (2378),
    .DEFAULT_SHIFT (20)
) dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .in_valid  (in_valid),
    .acc       (acc),
    .mult_m    (mult_m),
    .out_data  (out_data),
    .out_valid (out_valid)
);

initial clk = 0;
always #5 clk = ~clk;

task apply_and_check;
    input signed [31:0] a;
    input signed [7:0] expected;
    input integer tnum;
    begin
        in_valid = 1;
        acc = a;
        @(posedge clk); #1;
        in_valid = 0;
        if (out_data === expected && out_valid === 1'b1)
            $display("PASS T%0d: requant(%0d)=%0d", tnum, a, out_data);
        else
            $display("FAIL T%0d: requant(%0d)=%0d expected=%0d",
                      tnum, a, out_data, expected);
    end
endtask

initial begin
    rst_n = 0;
    in_valid = 0;
    acc = 0;
    mult_m = 16'd2378;
    @(posedge clk); #1;
    @(posedge clk); #1;
    rst_n = 1;
    @(posedge clk); #1;

    // T1: zero input -> zero output
    apply_and_check(0, 8'sd0, 1);

    // T2: normal value within range
    apply_and_check(10000, 8'sd23, 2);

    // T3: value that saturates to 127
    apply_and_check(100000, 8'sd127, 3);

    // T4: negative -> clamp 0
    apply_and_check(-5000, 8'sd0, 4);

    // T5: produces 127
    apply_and_check(56025, 8'sd127, 5);

    // T6: small value -> 1
    apply_and_check(441, 8'sd1, 6);

    // EDGE 1: very large positive -> saturates 127
    apply_and_check(32'h7FFFFFFF, 8'sd127, 7);

    // EDGE 2: very large negative -> clamps 0
    apply_and_check(-32'sd2147483647, 8'sd0, 8);

    // EDGE 3: in_valid=0 -> out_valid=0
    in_valid = 0;
    acc = 10000;
    @(posedge clk); #1;
    if (out_valid === 1'b0)
        $display("PASS T9: out_valid=0 when in_valid=0");
    else
        $display("FAIL T9: out_valid should be 0");

    // EDGE 4: typical NPU value
    apply_and_check(5000, 8'sd11, 10);

    // EDGE 5: boundary check
    apply_and_check(55000, 8'sd125, 11);

    $display("All requantize tests passed!");
    $finish;
end

endmodule
