`timescale 1ns/1ps
module nco_cfg_tb;
    reg         clk = 0, rst = 1, en = 0;
    reg  [15:0] fcw = 16'd0;
    wire [7:0]  sine;
    wire        square, pulse;

    integer errors = 0, checks = 0;
    real    t_prev = 0.0, dt, exp_dt;
    reg     skip = 1;               // ignore first pulse after any change
    reg [7:0] held;

    nco_cfg #(.ACC_W(24)) dut (
        .clk(clk), .rst(rst), .en(en), .fcw(fcw),
        .sine(sine), .square(square), .pulse(pulse)
    );

    always #5 clk = ~clk;           // 100 MHz

    // Check 1 and 2: pulse spacing matches fcw, and square is low after wrap
    always @(posedge pulse) begin
        if (skip) skip = 0;
        else begin
            dt     = $realtime - t_prev;
            exp_dt = 167772160.0 / fcw;       // 2^24 * 10 ns / fcw
            checks = checks + 1;
            if (dt < exp_dt - 20.0 || dt > exp_dt + 20.0) begin
                errors = errors + 1;
                $display("FAIL @%0t: pulse period %0.1f ns, expected %0.1f ns (fcw=%0d)",
                         $time, dt, exp_dt, fcw);
            end else
                $display("PASS @%0t: pulse period %0.1f ns, expected %0.1f ns (fcw=%0d)",
                         $time, dt, exp_dt, fcw);
        end
        t_prev = $realtime;
        #1;
        checks = checks + 1;
        if (square !== 1'b0) begin
            errors = errors + 1;
            $display("FAIL @%0t: square not low after wrap", $time);
        end
    end

    // Check 3: sine is never 0 (valid range is 1..255) once running
    always @(posedge clk) begin
        if (!rst && en) begin
            checks = checks + 1;
            if (sine === 8'd0 || ^sine === 1'bx) begin
                errors = errors + 1;
                $display("FAIL @%0t: sine out of range (%0d)", $time, sine);
            end
        end
    end

    initial begin
        $dumpfile("nco_cfg.vcd");
        $dumpvars(0, nco_cfg_tb);
        #50  rst = 0; en = 1;
        fcw = 16'h4000; skip = 1;
        #40000;
        fcw = 16'h8000; skip = 1;
        #20000;

        // Check 4: output holds while en = 0
        en = 0; #20; held = sine;
        #1000;
        checks = checks + 1;
        if (sine !== held) begin
            errors = errors + 1;
            $display("FAIL: sine changed while en=0");
        end else
            $display("PASS: sine held at %0d while en=0", held);

        en = 1; fcw = 16'h1000; skip = 1;
        #130000;

        $display("--------------------------------");
        $display("Checks: %0d   Errors: %0d", checks, errors);
        if (errors == 0 && checks > 0) $display("TEST PASSED");
        else                           $display("TEST FAILED");
        $finish;
    end
endmodule