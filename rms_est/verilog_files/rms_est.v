module rms_est (
    input        clk,
    input        rst,
    input  [7:0] x,
    output reg [7:0] rms,
    output reg   valid
);

    reg [7:0]  cnt;
    reg [22:0] acc;
    reg [14:0] radicand;

    reg [7:0]  root;
    reg [7:0]  mask;
    reg        busy;

    wire [8:0]  xs;
    wire [8:0]  mag;
    wire [15:0] sq;
    wire [22:0] sum_next;

    wire [7:0]  trial;
    wire [15:0] tsq;
    wire        ok;
    wire [7:0]  root_n;

    // Center the unsigned input around 128.
    assign xs = {1'b0, x} - 9'd128;

    // Absolute magnitude (0 to 128).
    assign mag = xs[8] ? (~xs + 9'd1) : xs;

    // Square of the magnitude (0 to 16384).
    assign sq = {8'd0, mag[7:0]} * {8'd0, mag[7:0]};

    // Running sum of squares.
    assign sum_next = acc + {7'd0, sq};

    // Bit-by-bit square root: try setting the current bit.
    assign trial  = root | mask;
    assign tsq    = {8'd0, trial} * {8'd0, trial};
    assign ok     = (tsq <= {1'b0, radicand});
    assign root_n = ok ? trial : root;

    always @(posedge clk) begin
        if (rst) begin
            cnt      <= 8'd0;
            acc      <= 23'd0;
            radicand <= 15'd0;
            root     <= 8'd0;
            mask     <= 8'd0;
            busy     <= 1'b0;
            rms      <= 8'd0;
            valid    <= 1'b0;
        end else begin
            valid <= 1'b0;
            cnt   <= cnt + 8'd1;            // wraps 255 -> 0 by itself

            // End of a 256-sample window: latch the mean of squares
            // (sum / 256, including the current sample) and start the root.
            if (cnt == 8'hFF) begin
                radicand <= sum_next[22:8];
                acc      <= 23'd0;
                root     <= 8'd0;
                mask     <= 8'h80;
                busy     <= 1'b1;
            end else begin
                acc <= sum_next;            // keeps accumulating during the root
            end

            // One square-root bit per clock (8 clocks total).
            if (busy) begin
                root <= root_n;
                mask <= mask >> 1;
                if (mask == 8'h01) begin
                    rms   <= root_n;
                    valid <= 1'b1;
                    busy  <= 1'b0;
                end
            end
        end
    end

endmodule