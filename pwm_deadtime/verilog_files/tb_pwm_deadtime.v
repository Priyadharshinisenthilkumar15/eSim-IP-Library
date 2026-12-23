`timescale 1ns/1ps
module tb_pwm_deadtime;
    localparam N = 3, W = 8, DW = 4;

    reg              clk = 0, rst_n = 0, enable = 0, fault = 0;
    reg  [W-1:0]     period = 0;
    reg  [N*W-1:0]   duty = 0;
    reg  [DW-1:0]    dead_time = 0;
    wire [N-1:0]     pwm_h, pwm_l;

    pwm_deadtime #(.N(N), .W(W), .DW(DW)) dut (
        .clk(clk), .rst_n(rst_n), .enable(enable), .fault(fault),
        .period(period), .duty(duty), .dead_time(dead_time),
        .pwm_h(pwm_h), .pwm_l(pwm_l));

    always #5 clk = ~clk;                       // 100 MHz

    integer errors = 0, tests = 0;

    // ---- continuous check: complementary outputs never overlap ----
        always @(posedge clk)
        if (rst_n && ((pwm_h & pwm_l) !== {N{1'b0}})) begin
            errors = errors + 1;
            $display("FAIL @%0t: shoot-through! h=%b l=%b", $time, pwm_h, pwm_l);
        end

    // ---- measure one full period and compare with expected counts ----
    integer k, ch, hc, lc, exp_h, exp_l;
    reg [W-1:0] dch;

    task run_case(input [W-1:0] p, input [W-1:0] d0, d1, d2, input [DW-1:0] dt);
    begin
        tests = tests + 1;
        period = p; dead_time = dt; duty = {d2, d1, d0};
        repeat (3*p + 5) @(posedge clk);        // settle
        for (ch = 0; ch < N; ch = ch + 1) begin
            // align to start of a period using channel's rising raw edge is hard,
            // so just count over exactly 'p' cycles (any window of one period works)
            hc = 0; lc = 0;
        end
        begin : measure
            integer hcnt [0:N-1];
            integer lcnt [0:N-1];
            for (ch = 0; ch < N; ch = ch + 1) begin hcnt[ch] = 0; lcnt[ch] = 0; end
            for (k = 0; k < p; k = k + 1) begin
                @(posedge clk); #1;
                for (ch = 0; ch < N; ch = ch + 1) begin
                    if (pwm_h[ch]) hcnt[ch] = hcnt[ch] + 1;
                    if (pwm_l[ch]) lcnt[ch] = lcnt[ch] + 1;
                end
            end
            for (ch = 0; ch < N; ch = ch + 1) begin
                dch = duty[ch*W +: W];
                if (dch == 0)        begin exp_h = 0;               exp_l = p; end
                else if (dch >= p)   begin exp_h = p;               exp_l = 0; end
                else begin
                    exp_h = (dch > dt)     ? dch - dt     : 0;
                    exp_l = (p - dch > dt) ? p - dch - dt : 0;
                end
                if (hcnt[ch] !== exp_h || lcnt[ch] !== exp_l) begin
                    errors = errors + 1;
                    $display("FAIL period=%0d duty=%0d dt=%0d ch%0d: h=%0d (exp %0d) l=%0d (exp %0d)",
                             p, dch, dt, ch, hcnt[ch], exp_h, lcnt[ch], exp_l);
                end
            end
        end
    end
    endtask

    // ---- dead-time gap measurement on channel 0 (falling h -> rising l) ----
    integer t_fall, t_rise, gap;
    task check_gap(input [DW-1:0] dt);
    begin
        tests = tests + 1;
        period = 100; dead_time = dt; duty = {8'd70, 8'd50, 8'd30};
        repeat (350) @(posedge clk);
        @(negedge pwm_h[0]); t_fall = $time;
        @(posedge pwm_l[0]); t_rise = $time;
        gap = (t_rise - t_fall) / 10;
        if (gap !== dt) begin
            errors = errors + 1;
            $display("FAIL gap: dead_time=%0d measured=%0d", dt, gap);
        end
    end
    endtask

    initial begin
        $dumpfile("pwm_deadtime.vcd");
        $dumpvars(0, tb_pwm_deadtime);

        repeat (3) @(posedge clk);
        rst_n = 1; enable = 1;

        // typical cases
        run_case(100, 30, 50, 70, 4);
        run_case(100, 10, 90, 50, 0);
        run_case(200, 100, 100, 100, 8);
        // edge cases
        run_case(100, 0, 100, 255, 4);       // duty 0, duty == period, duty > period
        run_case(100, 3, 98, 50, 5);         // on-time / off-time shorter than dead-time
        run_case(50, 25, 25, 25, 15);        // max dead-time

        // measured dead-time gap
        check_gap(1); check_gap(4); check_gap(10);

        // fault: all outputs must go low
        tests = tests + 1;
        period = 100; dead_time = 4; duty = {8'd70, 8'd50, 8'd30};
        repeat (150) @(posedge clk);
        fault = 1; repeat (3) @(posedge clk); #1;
        if (pwm_h !== 0 || pwm_l !== 0) begin
            errors = errors + 1; $display("FAIL fault: outputs not low");
        end
        fault = 0;
        repeat (200) @(posedge clk);

        // synchronous check: equal duty -> identical channels
        tests = tests + 1;
        duty = {8'd40, 8'd40, 8'd40};
        repeat (250) @(posedge clk);
        for (k = 0; k < 200; k = k + 1) begin
            @(posedge clk); #1;
            if (!(pwm_h[0] === pwm_h[1] && pwm_h[1] === pwm_h[2])) begin
                errors = errors + 1; $display("FAIL sync: channels differ"); k = 200;
            end
        end

        if (errors == 0) $display("PASS: all %0d tests passed", tests);
        else             $display("FAILED: %0d errors in %0d tests", errors, tests);
        $finish;
    end
endmodule