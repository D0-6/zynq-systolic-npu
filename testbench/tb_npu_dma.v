`timescale 1ns/1ps
// tb_npu_dma.v - Compares NPU AXI-Stream DMA output against Python hex vectors
module tb_npu_dma;

reg clk = 0;
always #5 clk = ~clk;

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

task axi_write(input [11:0] addr, input [31:0] data);
begin
    @(posedge clk);
    s_axi_awaddr <= addr;
    s_axi_awvalid <= 1'b1;
    s_axi_wdata <= data;
    s_axi_wvalid <= 1'b1;
    s_axi_bready <= 1'b1;
    @(posedge clk);
    while (!s_axi_awready || !s_axi_wready) @(posedge clk);
    s_axi_awvalid <= 1'b0;
    s_axi_wvalid <= 1'b0;
    while (!s_axi_bvalid) @(posedge clk);
    @(posedge clk);
    s_axi_bready <= 1'b0;
end
endtask

task axi_read(input [11:0] addr, output [31:0] data);
begin
    @(posedge clk);
    s_axi_araddr <= addr;
    s_axi_arvalid <= 1'b1;
    s_axi_rready <= 1'b1;
    @(posedge clk);
    while (!s_axi_arready) @(posedge clk);
    s_axi_arvalid <= 1'b0;
    while (!s_axi_rvalid) @(posedge clk);
    data = s_axi_rdata;
    @(posedge clk);
    s_axi_rready <= 1'b0;
end
endtask

reg [7:0] golden_in [0:783];
reg [7:0] golden_pool1 [0:1567];
reg [7:0] golden_pool2 [0:783];
reg signed [31:0] golden_logits [0:9];

reg signed [31:0] hw_logits [0:9];
integer logit_idx;

always @(posedge clk) begin
    if (!rst_n) begin
        logit_idx <= 0;
    end else if (dut.argmax_in_valid) begin
        if (logit_idx < 10) begin
            hw_logits[logit_idx] <= dut.argmax_logit;
            logit_idx <= logit_idx + 1;
        end
    end
end

function [7:0] read_bank_b_byte(input integer addr);
    integer row;
    begin
        row = addr >> 3;
        case (addr & 7)
            0: read_bank_b_byte = dut.u_abuf.mem_B0[row];
            1: read_bank_b_byte = dut.u_abuf.mem_B1[row];
            2: read_bank_b_byte = dut.u_abuf.mem_B2[row];
            3: read_bank_b_byte = dut.u_abuf.mem_B3[row];
            4: read_bank_b_byte = dut.u_abuf.mem_B4[row];
            5: read_bank_b_byte = dut.u_abuf.mem_B5[row];
            6: read_bank_b_byte = dut.u_abuf.mem_B6[row];
            7: read_bank_b_byte = dut.u_abuf.mem_B7[row];
        endcase
    end
endfunction

function [7:0] read_bank_a_byte(input integer addr);
    integer row;
    begin
        row = addr >> 3;
        case (addr & 7)
            0: read_bank_a_byte = dut.u_abuf.mem_A0[row];
            1: read_bank_a_byte = dut.u_abuf.mem_A1[row];
            2: read_bank_a_byte = dut.u_abuf.mem_A2[row];
            3: read_bank_a_byte = dut.u_abuf.mem_A3[row];
            4: read_bank_a_byte = dut.u_abuf.mem_A4[row];
            5: read_bank_a_byte = dut.u_abuf.mem_A5[row];
            6: read_bank_a_byte = dut.u_abuf.mem_A6[row];
            7: read_bank_a_byte = dut.u_abuf.mem_A7[row];
        endcase
    end
endfunction

integer i, m_pool1, m_pool2, m_logits, m_dma_tx, timeout_cnt, tx_cnt;
reg [31:0] rdata, pe_lo, pe_hi;
reg [31:0] dma_rx_pkt [0:12];
reg [7:0] hw_b;
reg tlast_ok, bp_stalled_ok;

initial begin
    $readmemh("D:/Projects/EDI-NPU/test_vectors/golden_input.hex", golden_in);
    $readmemh("D:/Projects/EDI-NPU/test_vectors/golden_pool1_nchw.hex", golden_pool1);
    $readmemh("D:/Projects/EDI-NPU/test_vectors/golden_pool2_nchw.hex", golden_pool2);
    $readmemh("D:/Projects/EDI-NPU/test_vectors/golden_logits.hex", golden_logits);

    rst_n = 0;
    s_axi_awaddr = 0; s_axi_awvalid = 0;
    s_axi_wdata = 0; s_axi_wvalid = 0; s_axi_bready = 0;
    s_axi_araddr = 0; s_axi_arvalid = 0; s_axi_rready = 0;
    s_axis_tdata = 0; s_axis_tkeep = 4'hF; s_axis_tvalid = 0; s_axis_tlast = 0;
    m_axis_tready = 0;
    #200; rst_n = 1; #200;

    // Stream 784B image over AXI-Stream (TLAST triggers inference)
    for (i = 0; i < 196; i = i + 1) begin
        @(posedge clk);
        s_axis_tdata <= {golden_in[4*i+3], golden_in[4*i+2], golden_in[4*i+1], golden_in[4*i]};
        s_axis_tkeep <= 4'hF;
        s_axis_tvalid <= 1'b1;
        s_axis_tlast <= (i == 195);
        while (!s_axis_tready) @(posedge clk);
    end
    @(posedge clk);
    s_axis_tvalid <= 1'b0;
    s_axis_tlast <= 1'b0;

    @(posedge clk);
    bp_stalled_ok = (s_axis_tready == 1'b0);

    timeout_cnt = 0;
    while (!m_axis_tvalid && timeout_cnt < 100000) begin
        @(posedge clk);
        timeout_cnt = timeout_cnt + 1;
    end
    if (!m_axis_tvalid) begin
        $display("TIMEOUT waiting for m_axis_tvalid");
        $finish;
    end

    // Hold m_axis_tready low briefly to check backpressure hold
    begin : hold_chk
        reg [31:0] held_word;
        held_word = m_axis_tdata;
        repeat (5) begin
            @(posedge clk);
            if (!m_axis_tvalid || m_axis_tdata !== held_word)
                bp_stalled_ok = 1'b0;
        end
    end

    tx_cnt = 0;
    tlast_ok = 1'b1;
    m_axis_tready <= 1'b1;
    while (tx_cnt < 13) begin
        @(posedge clk);
        if (m_axis_tvalid && m_axis_tready) begin
            dma_rx_pkt[tx_cnt] = m_axis_tdata;
            if ((tx_cnt < 12 && m_axis_tlast !== 1'b0) ||
                (tx_cnt == 12 && m_axis_tlast !== 1'b1)) begin
                tlast_ok = 1'b0;
            end
            tx_cnt = tx_cnt + 1;
        end
    end
    @(posedge clk);
    m_axis_tready <= 1'b0;

    m_pool1 = 0;
    for (i = 0; i < 1568; i = i + 1) begin
        hw_b = read_bank_b_byte(i);
        if (hw_b !== golden_pool1[i]) begin
            if (m_pool1 < 10)
                $display("Pool1 mismatch idx=%0d hw=0x%02x gold=0x%02x", i, hw_b, golden_pool1[i]);
            m_pool1 = m_pool1 + 1;
        end
    end

    m_pool2 = 0;
    for (i = 0; i < 784; i = i + 1) begin
        hw_b = read_bank_a_byte(i);
        if (hw_b !== golden_pool2[i]) begin
            if (m_pool2 < 10)
                $display("Pool2 mismatch idx=%0d hw=0x%02x gold=0x%02x", i, hw_b, golden_pool2[i]);
            m_pool2 = m_pool2 + 1;
        end
    end

    m_logits = 0;
    m_dma_tx = 0;
    for (i = 0; i < 10; i = i + 1) begin
        if (hw_logits[i] !== golden_logits[i]) begin
            $display("Logit mismatch cls=%0d hw=%0d gold=%0d", i, hw_logits[i], golden_logits[i]);
            m_logits = m_logits + 1;
        end
        if ($signed(dma_rx_pkt[i]) !== golden_logits[i]) begin
            $display("DMA logit mismatch cls=%0d dma=%0d gold=%0d", i, $signed(dma_rx_pkt[i]), golden_logits[i]);
            m_dma_tx = m_dma_tx + 1;
        end
    end

    axi_read(12'h008, rdata);
    axi_read(12'h01C, pe_lo);
    axi_read(12'h020, pe_hi);

    $display("pool1_err=%0d pool2_err=%0d logit_err=%0d dma_tx_err=%0d pred=%0d/%0d tlast=%0d stall=%0d pe_mask=0x%08x_%08x",
             m_pool1, m_pool2, m_logits, m_dma_tx, rdata[3:0], dma_rx_pkt[10][3:0],
             tlast_ok, bp_stalled_ok, pe_hi, pe_lo);
    if (m_pool1 == 0 && m_pool2 == 0 && m_logits == 0 && m_dma_tx == 0 &&
        tlast_ok && bp_stalled_ok &&
        dma_rx_pkt[10][3:0] == rdata[3:0] &&
        pe_lo == 32'hFFFF_FFFF && pe_hi == 32'hFFFF_FFFF &&
        dma_rx_pkt[11] == 32'hFFFF_FFFF && dma_rx_pkt[12] == 32'hFFFF_FFFF)
        $display("PASS");
    else
        $display("FAIL");
    $finish;
end

endmodule
