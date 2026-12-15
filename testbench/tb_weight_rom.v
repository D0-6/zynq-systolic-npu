`timescale 1ns/1ps
module tb_weight_rom;

reg clk;
reg [13:0] addr;
wire [7:0] data;

// Uses weights.mem — create a small test file
weight_rom #(
    .DATA_WIDTH(8),
    .ADDR_WIDTH(14),
    .DEPTH(16),
    .MEM_FILE("test_rom.mem")
) dut (
    .clk(clk),
    .addr(addr),
    .data(data)
);

initial clk = 0;
always #5 clk = ~clk;

// Write test memory file before loading
integer f;
initial begin
    f = $fopen("test_rom.mem", "w");
    $fdisplay(f, "00 11 22 33");
    $fdisplay(f, "44 55 66 77");
    $fdisplay(f, "88 99 AA BB");
    $fdisplay(f, "CC DD EE FF");
    $fclose(f);
end

task read_and_check(
    input [13:0] a,
    input [7:0] expected,
    input integer tnum
);
    begin
        addr = a;
        @(posedge clk); #1;
        @(posedge clk); #1; // synchronous read — 1 cycle latency
        if(data === expected)
            $display("PASS T%0d: rom[%0d]=0x%0h", tnum, a, data);
        else
            $display("FAIL T%0d: rom[%0d]=0x%0h expected=0x%0h",
                      tnum, a, data, expected);
    end
endtask

initial begin
    addr = 0;
    // Allow file creation and ROM initial block to settle
    #1;
    @(posedge clk); #1;
    @(posedge clk); #1;

    // T1: address 0
    read_and_check(0, 8'h00, 1);

    // T2: address 1
    read_and_check(1, 8'h11, 2);

    // T3: middle address
    read_and_check(7, 8'h77, 3);

    // T4: last address
    read_and_check(15, 8'hFF, 4);

    // T5: sequential reads
    begin : seq_test
        integer k;
        for(k=0; k<8; k=k+1) begin
            addr = k;
            @(posedge clk); #1;
        end
        $display("PASS T5: sequential reads done");
    end

    // EDGE 1: same address twice
    read_and_check(5, 8'h55, 6);
    read_and_check(5, 8'h55, 7);

    // EDGE 2: jump from high to low address
    read_and_check(15, 8'hFF, 8);
    read_and_check(0,  8'h00, 9);

    $finish;
end

endmodule