module nco_cfg #(
    parameter ACC_W = 24            // accumulator width: fout = fcw*fclk/2^ACC_W
)(
    input  wire        clk,
    input  wire        rst,         // active high, synchronous
    input  wire        en,
    input  wire [15:0] fcw,         // frequency control word
    output reg  [7:0]  sine,        // offset binary, 128 = zero
    output wire        square,      // accumulator MSB
    output reg         pulse        // one clk pulse per full cycle
);
    reg  [ACC_W-1:0] acc;
    wire [ACC_W:0]   sum = {1'b0, acc} + {{(ACC_W-16){1'b0}}, fcw};

    wire [5:0] ph   = acc[ACC_W-1 -: 6];   // top 6 bits: 64 points per cycle
    wire [1:0] quad = ph[5:4];
    wire [3:0] idx  = ph[3:0];
    wire [4:0] ridx = 5'd16 - {1'b0, idx}; // mirrored index for odd quadrants
    wire [4:0] aidx = quad[0] ? ridx : {1'b0, idx};

    // quarter-wave amplitude table: round(127*sin(i*pi/32)), i = 0..16
    reg [6:0] amp;
    always @(*) begin
        case (aidx)
            5'd0:  amp = 7'd0;    5'd1:  amp = 7'd12;
            5'd2:  amp = 7'd25;   5'd3:  amp = 7'd37;
            5'd4:  amp = 7'd49;   5'd5:  amp = 7'd60;
            5'd6:  amp = 7'd71;   5'd7:  amp = 7'd81;
            5'd8:  amp = 7'd90;   5'd9:  amp = 7'd98;
            5'd10: amp = 7'd106;  5'd11: amp = 7'd112;
            5'd12: amp = 7'd117;  5'd13: amp = 7'd122;
            5'd14: amp = 7'd125;  5'd15: amp = 7'd126;
            default: amp = 7'd127;
        endcase
    end

    assign square = acc[ACC_W-1];

    always @(posedge clk) begin
        if (rst) begin
            acc   <= {ACC_W{1'b0}};
            sine  <= 8'd128;
            pulse <= 1'b0;
        end else if (en) begin
            acc   <= sum[ACC_W-1:0];
            pulse <= sum[ACC_W];                      // overflow = cycle done
            sine  <= quad[1] ? (8'd128 - {1'b0, amp})
                             : (8'd128 + {1'b0, amp});
        end
    end
endmodule