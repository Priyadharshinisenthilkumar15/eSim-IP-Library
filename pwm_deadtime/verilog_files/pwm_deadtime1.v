// Multi-Channel Synchronous PWM Controller with Programmable Dead-Time
// - One shared counter -> all channels are phase-aligned (synchronous)
// - Complementary outputs per channel (pwm_h / pwm_l)
// - Dead-time inserted on BOTH edges: both outputs are low for DEAD_TIME clocks
// - fault / !enable forces all outputs low immediately
//
// Behaviour notes:
//   duty = 0        -> pwm_h always 0, pwm_l always 1
//   duty >= period  -> pwm_h always 1, pwm_l always 0
//   period = 0      -> treated as 1 (counter stays at 0)
module pwm_deadtime #(
    parameter N  = 3,   // number of channels
    parameter W  = 8,   // counter / period / duty width
    parameter DW = 4    // dead-time width
)(
    input              clk,
    input              rst_n,
    input              enable,
    input              fault,
    input  [W-1:0]     period,          // PWM period in clock cycles
    input  [N*W-1:0]   duty,            // packed: channel i = duty[i*W +: W]
    input  [DW-1:0]    dead_time,       // dead-time in clock cycles
    output reg [N-1:0] pwm_h,
    output reg [N-1:0] pwm_l
);

    // ---------------- shared counter ----------------
    reg [W-1:0] cnt;
    wire [W-1:0] last = (period == 0) ? {W{1'b0}} : (period - 1'b1);
    wire run = enable & ~fault;

    always @(posedge clk) begin
        if (!rst_n || !run)
            cnt <= {W{1'b0}};
        else if (cnt >= last)
            cnt <= {W{1'b0}};
        else
            cnt <= cnt + 1'b1;
    end

    // ---------------- per-channel logic ----------------
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : ch
            wire [W-1:0] d   = duty[i*W +: W];
            wire         raw = (cnt < d);        // un-delayed PWM
            reg          prev;
            reg [DW-1:0] dt;

            always @(posedge clk) begin
                if (!rst_n || !run) begin
                    pwm_h[i] <= 1'b0;
                    pwm_l[i] <= 1'b0;
                    prev     <= 1'b0;
                    dt       <= {DW{1'b0}};
                end else begin
                    prev <= raw;
                    if (raw != prev) begin
                        // edge: drop both outputs, start dead-time
                        if (dead_time == 0) begin
                            pwm_h[i] <= raw;
                            pwm_l[i] <= ~raw;
                        end else begin
                            pwm_h[i] <= 1'b0;
                            pwm_l[i] <= 1'b0;
                            dt       <= dead_time - 1'b1;
                        end
                    end else if (dt != 0) begin
                        dt <= dt - 1'b1;          // waiting out dead-time
                    end else begin
                        pwm_h[i] <= raw;          // dead-time over
                        pwm_l[i] <= ~raw;
                    end
                end
            end
        end
    endgenerate

endmodule