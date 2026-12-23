`timescale 1ns/1ps
// Self-checking testbench for matched_filter.v  (Icarus Verilog + GTKWave)
// Run:  iverilog -o mf.vvp matched_filter.v tb_matched_filter.v && vvp mf.vvp
//       gtkwave tb_matched_filter.vcd
module tb_matched_filter;

    reg         clk = 0;
    reg         rst = 1;
    reg         in_valid = 0;
    reg  [7:0]  in_data = 0;
    reg         coef_we = 0;
    reg  [3:0]  coef_addr = 0;
    reg  [7:0]  coef_data = 0;
    reg  [7:0]  threshold = 0;

    wire        out_valid;
    wire [19:0] y_out;
    wire        match_detect;
    wire        peak_flag;

    matched_filter dut (
        .clk(clk), .rst(rst),
        .in_valid(in_valid), .in_data(in_data),
        .coef_we(coef_we), .coef_addr(coef_addr), .coef_data(coef_data),
        .threshold(threshold),
        .out_valid(out_valid), .y_out(y_out),
        .match_detect(match_detect), .peak_flag(peak_flag)
    );

    always #5 clk = ~clk;   // 100 MHz

    wire signed [19:0] y_s = y_out;

    // ---------------- template: Barker-13 padded to 16 -----------------
    reg signed [7:0] tmpl [0:15];
    integer k;
    initial begin
        // +1 +1 +1 +1 +1 -1 -1 +1 +1 -1 +1 -1 +1  then 3 zeros
        tmpl[0]=1;  tmpl[1]=1;  tmpl[2]=1;  tmpl[3]=1;  tmpl[4]=1;
        tmpl[5]=-1; tmpl[6]=-1; tmpl[7]=1;  tmpl[8]=1;  tmpl[9]=-1;
        tmpl[10]=1; tmpl[11]=-1; tmpl[12]=1;
        tmpl[13]=0; tmpl[14]=0; tmpl[15]=0;
    end

    localparam AMP = 16;

    // ---------------- checking bookkeeping -----------------------------
    integer errors = 0;
    integer peak_count = 0;
    integer match_count = 0;
    integer max_y = -1000000;
    integer max_idx = 0;
    integer out_idx = 0;
    integer sidelobe_max = 0;

    // ---------------- helper tasks -------------------------------------
    task send_sample(input signed [7:0] v);
        begin
            @(negedge clk);
            in_valid = 1; in_data = v;
            @(negedge clk);
            in_valid = 0; in_data = 0;
        end
    endtask

    task send_sample_nogap(input signed [7:0] v);
        begin
            @(negedge clk);
            in_valid = 1; in_data = v;
        end
    endtask

    task load_template(input integer reversed_flag);
        integer t;
        begin
            for (t = 0; t < 16; t = t + 1) begin
                @(negedge clk);
                coef_we   = 1;
                coef_addr = t[3:0];
                // h[k] = s[15-k]  (time-reversed) * AMP
                coef_data = tmpl[15 - t] * AMP;
            end
            @(negedge clk);
            coef_we = 0;
        end
    endtask

    task send_template;
        integer t;
        begin
            for (t = 0; t < 16; t = t + 1)
                send_sample_nogap(tmpl[t] * AMP);
            @(negedge clk); in_valid = 0; in_data = 0;
        end
    endtask

    task send_zeros(input integer n);
        integer t;
        begin
            for (t = 0; t < n; t = t + 1)
                send_sample_nogap(8'sd0);
            @(negedge clk); in_valid = 0; in_data = 0;
        end
    endtask

    // ---------------- output monitor -----------------------------------
    always @(posedge clk) begin
        if (out_valid) begin
            out_idx = out_idx + 1;
            if (y_s > max_y) begin max_y = y_s; max_idx = out_idx; end
            if (peak_flag)   peak_count  = peak_count + 1;
            if (match_detect) match_count = match_count + 1;
            $display("%0t  out#%0d  y=%0d  match=%b peak=%b", $time, out_idx, y_s, match_detect, peak_flag);
        end
    end

    // ---------------- main stimulus ------------------------------------
    integer seed = 7;
    integer n;
    reg signed [7:0] noisy;

    initial begin
        $dumpfile("tb_matched_filter.vcd");
        $dumpvars(0, tb_matched_filter);

        // reset
        repeat (4) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);

        // threshold: 200 * 16 = 3200  (peak expected 13*256 = 3328)
        threshold = 8'd200;

        // TEST 1: load Barker-13 template, zeros -> template -> zeros
        load_template(1);
        $display("---- TEST 1: clean Barker-13 ----");
        send_zeros(20);
        send_template;
        send_zeros(20);
        repeat (12) @(negedge clk);

        if (max_y !== 3328) begin
            $display("FAIL T1: max y = %0d, expected 3328", max_y);
            errors = errors + 1;
        end else $display("PASS T1: peak = 3328 (13 * 16 * 16)");
        if (peak_count !== 1) begin
            $display("FAIL T1: peak_count = %0d, expected 1", peak_count);
            errors = errors + 1;
        end else $display("PASS T1: exactly one peak_flag");
        if (match_count !== 1) begin
            $display("FAIL T1: match_count = %0d, expected 1", match_count);
            errors = errors + 1;
        end else $display("PASS T1: exactly one match_detect");

        // TEST 2: random noise only -> no detection
        $display("---- TEST 2: noise only ----");
        peak_count = 0; match_count = 0;
        for (n = 0; n < 60; n = n + 1) begin
            noisy = ($random(seed) % 9);          // about +/-8
            send_sample_nogap(noisy);
        end
        @(negedge clk); in_valid = 0;
        repeat (12) @(negedge clk);
        if (peak_count !== 0 || match_count !== 0) begin
            $display("FAIL T2: false detection (peak=%0d match=%0d)", peak_count, match_count);
            errors = errors + 1;
        end else $display("PASS T2: no false detection on noise");

        // TEST 3: template with gaps in in_valid (stalls) -> still detects
        $display("---- TEST 3: template with valid gaps ----");
        peak_count = 0; match_count = 0;
        send_zeros(20);
        for (n = 0; n < 16; n = n + 1) begin
            send_sample(tmpl[n] * AMP);        // 1 valid, 1 idle
        end
        send_zeros(20);
        repeat (12) @(negedge clk);
        if (peak_count !== 1) begin
            $display("FAIL T3: peak_count = %0d, expected 1", peak_count);
            errors = errors + 1;
        end else $display("PASS T3: peak detected despite valid gaps");

        // TEST 4: reload inverted template -> original template gives negative, no match
        $display("---- TEST 4: reload different template ----");
        peak_count = 0; match_count = 0;
        for (k = 0; k < 16; k = k + 1) begin
            @(negedge clk);
            coef_we = 1; coef_addr = k[3:0];
            coef_data = -(tmpl[15 - k] * AMP);
        end
        @(negedge clk); coef_we = 0;
        send_zeros(20);
        send_template;
        send_zeros(20);
        repeat (12) @(negedge clk);
        if (peak_count !== 0 || match_count !== 0) begin
            $display("FAIL T4: unexpected detect with inverted template (peak=%0d match=%0d)", peak_count, match_count);
            errors = errors + 1;
        end else $display("PASS T4: inverted template does not match");

        // TEST 5: reset mid-stream clears outputs
        $display("---- TEST 5: reset ----");
        rst = 1;
        repeat (3) @(negedge clk);
        rst = 0;
        @(negedge clk);
        if (out_valid !== 0 || peak_flag !== 0 || match_detect !== 0) begin
            $display("FAIL T5: outputs not cleared by reset");
            errors = errors + 1;
        end else $display("PASS T5: reset clears outputs");

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("%0d TEST(S) FAILED", errors);
        $finish;
    end

endmodule