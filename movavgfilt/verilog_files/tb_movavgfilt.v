`timescale 1ns/1ps
module tb_movavgfilt;

    reg        clk = 0, rst = 1, en = 0;
    reg  [2:0] win_sel = 0;
    reg  [7:0] din = 0;
    wire [7:0] dout;
    wire       valid;

    movavgfilt dut (.clk(clk), .rst(rst), .en(en), .win_sel(win_sel),
                    .din(din), .dout(dout), .valid(valid));

    always #5 clk = ~clk;

    // ---------------- reference model ----------------
    reg [7:0] hist [0:31];
    integer   n_cur, sel_cur, cnt_m;
    integer   errors = 0, checks = 0;

    task model_clear;
        integer k;
        begin
            for (k = 0; k < 32; k = k + 1) hist[k] = 0;
            cnt_m = 0;
        end
    endtask

    // change window only (DUT flushes itself when the select changes)
    task set_win(input [2:0] w);
        begin
            @(negedge clk);
            en = 0;
            win_sel = w;
            sel_cur = (w > 5) ? 5 : w;
            n_cur   = 1 << sel_cur;
            model_clear;
            @(posedge clk); #1;
        end
    endtask

    // change window and also pulse reset (always flushes)
    task set_win_rst(input [2:0] w);
        begin
            @(negedge clk);
            en = 0;
            rst = 1;
            win_sel = w;
            sel_cur = (w > 5) ? 5 : w;
            n_cur   = 1 << sel_cur;
            model_clear;
            @(posedge clk); #1;
            @(negedge clk);
            rst = 0;
        end
    endtask

    task push(input [7:0] x);
        integer k, s, expd;
        reg     expv;
        begin
            @(negedge clk);
            din = x; en = 1;
            for (k = 31; k > 0; k = k - 1) hist[k] = hist[k-1];
            hist[0] = x;
            s = 0;
            for (k = 0; k < n_cur; k = k + 1) s = s + hist[k];
            expd = s >> sel_cur;
            if (cnt_m < 32) cnt_m = cnt_m + 1;
            expv = (cnt_m >= n_cur);
            @(posedge clk); #1;
            checks = checks + 1;
            if (dout !== expd[7:0] || valid !== expv) begin
                errors = errors + 1;
                $display("FAIL t=%0t win=%0d din=%0d dout=%0d (exp %0d) valid=%b (exp %b)",
                         $time, n_cur, x, dout, expd, valid, expv);
            end
        end
    endtask

    integer w, j;
        integer s_hold, k_hold;

    initial begin
        $dumpfile("movavgfilt.vcd");
        $dumpvars(0, tb_movavgfilt);

        repeat (3) @(posedge clk);
        rst = 0;

        // every window setting (6 and 7 should behave like 5)
        for (w = 0; w <= 7; w = w + 1) begin
            set_win_rst(w);
            for (j = 0; j < 40; j = j + 1) push(8'd100);                  // constant
            for (j = 0; j < 40; j = j + 1) push(8'd200);                  // step
            for (j = 0; j < 64; j = j + 1) push(j * 4);                   // ramp
            for (j = 0; j < 40; j = j + 1) push(j == 5 ? 8'd255 : 8'd0);  // impulse
            for (j = 0; j < 40; j = j + 1) push(8'd255);                  // max stress
            for (j = 0; j < 200; j = j + 1) push($random);                // random
        end

        // output must hold while en = 0
        set_win(3);
        for (j = 0; j < 20; j = j + 1) push(8'd50 + j);
               @(negedge clk); en = 0; din = 8'd255;
        repeat (5) begin
            @(posedge clk); #1;
            checks = checks + 1;
            s_hold = 0;
            for (k_hold = 0; k_hold < 8; k_hold = k_hold + 1)
                s_hold = s_hold + hist[k_hold];
            if (dout !== ((s_hold >> 3) & 8'hFF)) begin
                errors = errors + 1;
                $display("FAIL: output changed while en=0");
            end
        end

        // mid-stream window changes (DUT must flush itself)
        for (j = 0; j < 30; j = j + 1) push($random);
        set_win(5);
        for (j = 0; j < 100; j = j + 1) push($random);
        set_win(1);
        for (j = 0; j < 30; j = j + 1) push($random);

        // reset in mid-operation
                @(negedge clk); en = 0; rst = 1;
        @(posedge clk); #1;
        if (dout !== 8'd0 || valid !== 1'b0) begin
            errors = errors + 1;
            $display("FAIL: reset did not clear outputs");
        end
        @(negedge clk); rst = 0;
        model_clear;
        for (j = 0; j < 20; j = j + 1) push($random);

        $display("--------------------------------------");
        $display("Checks: %0d   Errors: %0d", checks, errors);
        if (errors == 0) $display("RESULT: PASS");
        else             $display("RESULT: FAIL");
        $finish;
    end

endmodule