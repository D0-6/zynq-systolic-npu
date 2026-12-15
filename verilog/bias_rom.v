// bias_rom.v
// Pre-quantized 32-bit biases for all 3 layers of EDI-NPU (Conv1, Conv2, Linear).
// Total: 8 + 16 + 10 = 34 values. Synthesizes as distributed LUT ROM.
module bias_rom (
    input  wire [1:0]  layer,    // 2'b00: Conv1, 2'b01: Conv2, 2'b10: Linear
    input  wire [3:0]  channel,  // Channel / class index
    output reg signed [31:0] bias
);

always @(*) begin
    case (layer)
        2'b00: begin // Conv1: 8 biases
            case (channel[2:0])
                3'd0: bias = 32'sh00000945;
                3'd1: bias = -32'sd1979; // 32'shfffff845
                3'd2: bias = -32'sd112;  // 32'shffffff90
                3'd3: bias = 32'sh0000000f;
                3'd4: bias = -32'sd57;   // 32'shffffffc7
                3'd5: bias = 32'sh000003f3;
                3'd6: bias = -32'sd3529; // 32'shfffff237
                3'd7: bias = 32'sh00000e0b;
                default: bias = 32'sd0;
            endcase
        end

        2'b01: begin // Conv2: 16 biases
            case (channel)
                4'd0:  bias = -32'sd1379; // 32'shfffffa9d
                4'd1:  bias = -32'sd600;  // 32'shfffffda9
                4'd2:  bias = -32'sd969;  // 32'shfffffc37
                4'd3:  bias = -32'sd694;  // 32'shfffffd4a
                4'd4:  bias = -32'sd1469; // 32'shfffffa43
                4'd5:  bias = -32'sd962;  // 32'shfffffc3e
                4'd6:  bias = 32'sh000001df;
                4'd7:  bias = -32'sd203;  // 32'shffffff35
                4'd8:  bias = -32'sd1506; // 32'shfffffa1e
                4'd9:  bias = 32'sh0000012c;
                4'd10: bias = 32'sh00000197;
                4'd11: bias = -32'sd1378; // 32'shfffffa9e
                4'd12: bias = -32'sd171;  // 32'shffffff55
                4'd13: bias = 32'sh0000026c;
                4'd14: bias = 32'sh0000010f;
                4'd15: bias = -32'sd517;  // 32'shfffffdfb
                default: bias = 32'sd0;
            endcase
        end

        2'b10: begin // Linear: 10 biases
            case (channel)
                4'd0: bias = 32'sh00000015;
                4'd1: bias = 32'sh00000012;
                4'd2: bias = 32'sh0000000c;
                4'd3: bias = -32'sd143; // 32'shffffff71
                4'd4: bias = -32'sd100; // 32'shffffff9c
                4'd5: bias = -32'sd18;  // 32'shffffffee
                4'd6: bias = 32'sh00000041;
                4'd7: bias = 32'sh0000000f;
                4'd8: bias = 32'sh00000007;
                4'd9: bias = 32'sh00000009;
                default: bias = 32'sd0;
            endcase
        end

        default: bias = 32'sd0;
    endcase
end

endmodule

