// axi4_lite_slave.v - AXI4-Lite control and debug registers (base 0x4000_0000)
//   0x00 CTRL         [W]   bit 0: start pulse
//   0x04 STATUS       [R]   bit 0: done, bit 1: array_active
//   0x08 RESULT       [R]   bits[3:0]: predicted digit
//   0x0C IMG_ADDR     [W]   bits[10:0]: start write addr
//   0x10 IMG_DATA     [W]   bits[7:0]: pixel byte (auto-increment)
//   0x14 PE_ADDR      [W/R] bits[5:0]: PE select (0..63)
//   0x18 PE_ACC       [R]   PE accumulator value
//   0x1C PE_ACTIVE_LO [R]   PE active mask [31:0]
//   0x20 PE_ACTIVE_HI [R]   PE active mask [63:32]
module axi4_lite_slave (
    input wire clk,
    input wire rst_n,

    input wire [11:0] s_axi_awaddr,
    input wire s_axi_awvalid,
    output reg s_axi_awready,

    input wire [31:0] s_axi_wdata,
    input wire s_axi_wvalid,
    output reg s_axi_wready,

    output reg s_axi_bvalid,
    input wire s_axi_bready,

    input wire [11:0] s_axi_araddr,
    input wire s_axi_arvalid,
    output reg s_axi_arready,

    output reg [31:0] s_axi_rdata,
    output reg s_axi_rvalid,
    input wire s_axi_rready,

    output reg npu_start,
    input wire npu_done,
    input wire [3:0] digit_out,

    output reg img_wr_en,
    output reg [10:0] img_wr_addr,
    output reg [7:0] img_wr_data,

    output reg [5:0] pe_mon_addr,
    input wire [31:0] pe_mon_acc,
    input wire array_active,
    input wire [63:0] pe_active_mask
);

wire [7:0] awaddr_dec = s_axi_awaddr[7:0];
wire [7:0] araddr_dec = s_axi_araddr[7:0];

// Clamp optional debug ports so unit testbenches leaving them open do not see X
wire safe_array_active = (array_active === 1'b1) ? 1'b1 : 1'b0;
wire [31:0] safe_pe_mon_acc = (^pe_mon_acc === 1'bx || ^pe_mon_acc === 1'bz) ? 32'd0 : pe_mon_acc;
wire [63:0] safe_pe_mask = (^pe_active_mask === 1'bx || ^pe_active_mask === 1'bz) ? 64'd0 : pe_active_mask;

always @(posedge clk) begin
    if (!rst_n) begin
        s_axi_awready <= 1'b0;
        s_axi_wready <= 1'b0;
        s_axi_bvalid <= 1'b0;
        npu_start <= 1'b0;
        img_wr_en <= 1'b0;
        img_wr_addr <= 11'd0;
        img_wr_data <= 8'd0;
        pe_mon_addr <= 6'd0;
    end else begin
        npu_start <= 1'b0;
        img_wr_en <= 1'b0;

        if (img_wr_en) begin
            img_wr_addr <= img_wr_addr + 11'd1;
        end

        if (s_axi_awvalid && s_axi_wvalid && !s_axi_awready && !s_axi_bvalid) begin
            s_axi_awready <= 1'b1;
            s_axi_wready <= 1'b1;
            s_axi_bvalid <= 1'b1;

            case (awaddr_dec)
                8'h00: if (s_axi_wdata[0]) npu_start <= 1'b1;
                8'h0C: img_wr_addr <= s_axi_wdata[10:0];
                8'h10: begin
                    img_wr_en <= 1'b1;
                    img_wr_data <= s_axi_wdata[7:0];
                end
                8'h14: pe_mon_addr <= s_axi_wdata[5:0];
                default: ;
            endcase
        end else begin
            s_axi_awready <= 1'b0;
            s_axi_wready <= 1'b0;
        end

        if (s_axi_bready && s_axi_bvalid) begin
            s_axi_bvalid <= 1'b0;
        end
    end
end

always @(posedge clk) begin
    if (!rst_n) begin
        s_axi_arready <= 1'b0;
        s_axi_rvalid <= 1'b0;
        s_axi_rdata <= 32'd0;
    end else begin
        if (s_axi_arvalid && !s_axi_arready && !s_axi_rvalid) begin
            s_axi_arready <= 1'b1;
            s_axi_rvalid <= 1'b1;
            case (araddr_dec)
                8'h04: s_axi_rdata <= {30'b0, safe_array_active, npu_done};
                8'h08: s_axi_rdata <= {28'b0, digit_out};
                8'h14: s_axi_rdata <= {26'b0, pe_mon_addr};
                8'h18: s_axi_rdata <= safe_pe_mon_acc;
                8'h1C: s_axi_rdata <= safe_pe_mask[31:0];
                8'h20: s_axi_rdata <= safe_pe_mask[63:32];
                default: s_axi_rdata <= 32'd0;
            endcase
        end else begin
            s_axi_arready <= 1'b0;
        end

        if (s_axi_rready && s_axi_rvalid) begin
            s_axi_rvalid <= 1'b0;
        end
    end
end

endmodule
