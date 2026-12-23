// Multi-Channel Synchronous PWM Controller with Programmable Dead-Time
// NgVeri-friendly: NO parameters, NO generate loops, all port widths are
// plain numbers (3 channels, 8-bit period/duty, 4-bit dead-time).
//
//   duty[7:0]   -> channel 0
//   duty[15:8]  -> channel 1
//   duty[23:16] -> channel 2
//
// duty = 0       -> pwm_h always 0, pwm_l always 1
// duty >= period -> pwm_h always 1, pwm_l always 0
// period = 0     -> treated as 1
// fault / !enable forces all outputs low and resets the counter

module pwm_deadtime (
    input         clk,
    input         rst_n,
    input         enable,
    input         fault,
    input  [7:0]  period,
    input  [23:0] duty,
    input  [3:0]  dead_time,
    output [2:0]  pwm_h,
    output [2:0]  pwm_l
);

    // ---------------- shared counter ----------------
    reg  [7:0] cnt;
    wire [7:0] last = (period == 8'd0) ? 8'd0 : (period - 8'd1);
    wire       run  = enable & ~fault;

    always @(posedge clk) begin
        if (!rst_n || !run)
            cnt <= 8'd0;
        else if (cnt >= last)
            cnt <= 8'd0;
        else
            cnt <= cnt + 8'd1;
    end

    // ---------------- channel 0 ----------------
    wire       raw0 = (cnt < duty[7:0]);
    reg        prev0, h0, l0;
    reg  [3:0] dt0;

    always @(posedge clk) begin
        if (!rst_n || !run) begin
            h0 <= 1'b0; l0 <= 1'b0; prev0 <= 1'b0; dt0 <= 4'd0;
        end else begin
            prev0 <= raw0;
            if (raw0 != prev0) begin
                if (dead_time == 4'd0) begin
                    h0 <= raw0; l0 <= ~raw0;
                end else begin
                    h0 <= 1'b0; l0 <= 1'b0; dt0 <= dead_time - 4'd1;
                end
            end else if (dt0 != 4'd0) begin
                dt0 <= dt0 - 4'd1;
            end else begin
                h0 <= raw0; l0 <= ~raw0;
            end
        end
    end

    // ---------------- channel 1 ----------------
    wire       raw1 = (cnt < duty[15:8]);
    reg        prev1, h1, l1;
    reg  [3:0] dt1;

    always @(posedge clk) begin
        if (!rst_n || !run) begin
            h1 <= 1'b0; l1 <= 1'b0; prev1 <= 1'b0; dt1 <= 4'd0;
        end else begin
            prev1 <= raw1;
            if (raw1 != prev1) begin
                if (dead_time == 4'd0) begin
                    h1 <= raw1; l1 <= ~raw1;
                end else begin
                    h1 <= 1'b0; l1 <= 1'b0; dt1 <= dead_time - 4'd1;
                end
            end else if (dt1 != 4'd0) begin
                dt1 <= dt1 - 4'd1;
            end else begin
                h1 <= raw1; l1 <= ~raw1;
            end
        end
    end

    // ---------------- channel 2 ----------------
    wire       raw2 = (cnt < duty[23:16]);
    reg        prev2, h2, l2;
    reg  [3:0] dt2;

    always @(posedge clk) begin
        if (!rst_n || !run) begin
            h2 <= 1'b0; l2 <= 1'b0; prev2 <= 1'b0; dt2 <= 4'd0;
        end else begin
            prev2 <= raw2;
            if (raw2 != prev2) begin
                if (dead_time == 4'd0) begin
                    h2 <= raw2; l2 <= ~raw2;
                end else begin
                    h2 <= 1'b0; l2 <= 1'b0; dt2 <= dead_time - 4'd1;
                end
            end else if (dt2 != 4'd0) begin
                dt2 <= dt2 - 4'd1;
            end else begin
                h2 <= raw2; l2 <= ~raw2;
            end
        end
    end

    // ---------------- outputs ----------------
    assign pwm_h = {h2, h1, h0};
    assign pwm_l = {l2, l1, l0};

endmodule