// npu_controller.v
// Orchestrates multi-layer execution of Conv1, Conv2, Linear, and ArgMax.
// Controls ping-pong activation buffer selection (buf_sel) and address generator triggers.
module npu_controller (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,        // 1-cycle pulse from AXI slave
    input  wire        addr_done,    // asserted when addr_gen completes a layer

    output reg         addr_start,   // starts addr_gen for current layer
    output reg  [1:0]  layer,        // 2'b00: Conv1, 2'b01: Conv2, 2'b10: Linear
    output reg         buf_sel,      // 0: read A / write B;  1: read B / write A
    output reg         done          // 1: full inference finished
);

localparam S_IDLE        = 3'd0;
localparam S_CONV1_START = 3'd1;
localparam S_CONV1_WAIT  = 3'd2;
localparam S_CONV2_START = 3'd3;
localparam S_CONV2_WAIT  = 3'd4;
localparam S_LIN_START   = 3'd5;
localparam S_LIN_WAIT    = 3'd6;
localparam S_DONE        = 3'd7;

reg [2:0] state, next_state;

always @(posedge clk) begin
    if (!rst_n) begin
        state <= S_IDLE;
    end else begin
        state <= next_state;
    end
end

always @(*) begin
    next_state = state;
    case (state)
        S_IDLE:        if (start)     next_state = S_CONV1_START;
        S_CONV1_START:                next_state = S_CONV1_WAIT;
        S_CONV1_WAIT:  if (addr_done) next_state = S_CONV2_START;
        S_CONV2_START:                next_state = S_CONV2_WAIT;
        S_CONV2_WAIT:  if (addr_done) next_state = S_LIN_START;
        S_LIN_START:                  next_state = S_LIN_WAIT;
        S_LIN_WAIT:    if (addr_done) next_state = S_DONE;
        S_DONE:        if (start)     next_state = S_CONV1_START;
        default:                      next_state = S_IDLE;
    endcase
end

always @(*) begin
    addr_start = 1'b0;
    layer      = 2'b00;
    buf_sel    = 1'b0;
    done       = 1'b0;

    case (state)
        S_IDLE: begin
            buf_sel = 1'b0;
        end

        S_CONV1_START: begin
            addr_start = 1'b1;
            layer      = 2'b00;
            buf_sel    = 1'b0; // Read A (image), Write B (Conv1 pooled outputs)
        end

        S_CONV1_WAIT: begin
            addr_start = 1'b0;
            layer      = 2'b00;
            buf_sel    = 1'b0;
        end

        S_CONV2_START: begin
            addr_start = 1'b1;
            layer      = 2'b01;
            buf_sel    = 1'b1; // Read B (Conv1 outputs), Write A (Conv2 pooled outputs)
        end

        S_CONV2_WAIT: begin
            addr_start = 1'b0;
            layer      = 2'b01;
            buf_sel    = 1'b1;
        end

        S_LIN_START: begin
            addr_start = 1'b1;
            layer      = 2'b10;
            buf_sel    = 1'b0; // Read A (Conv2 features)
        end

        S_LIN_WAIT: begin
            addr_start = 1'b0;
            layer      = 2'b10;
            buf_sel    = 1'b0;
        end

        S_DONE: begin
            done = 1'b1;
        end
    endcase
end

endmodule
