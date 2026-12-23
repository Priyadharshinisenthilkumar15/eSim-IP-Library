`timescale 1ns/1ps
// ============================================================================
//  tb_goertzel_det : self-checking testbench for the parameterised goertzel_det
//
//  The testbench contains one checker module (goertzel_chk) that wraps a DUT
//  with its own parameters, its own stimulus and its own reference model.
//  The top module instantiates 10 checkers with different settings:
//
//    cfg 0..3  the four tones of the first version (500/1000/1500/2000 Hz, fs 8 kHz, N 64)
//    cfg 4     1234 Hz, fs 10 kHz, N = 100   (not a power of two, non-integer bin)
//    cfg 5     50 Hz,   fs 1 kHz,  N = 50
//    cfg 6     1 kHz,   fs 48 kHz, N = 128, 12-bit samples
//    cfg 7     997.5 Hz, fs 8 kHz, N = 205   (odd block length, fractional frequency)
//    cfg 8     100 Hz,  fs 8 kHz   (low frequency)
//    cfg 9     3800 Hz, fs 8 kHz   (close to fs/2)
//
//  Every block is compared against an independent real-number reference:
//      P_ref = | sum x[n] * exp(-j*2*pi*F_TARGET/FS*n) |^2
//      power_out expected = min(255, floor(P_ref / 2^shift)), tolerance 1 + exp/64
//      detect    expected = (P_ref >= (THRESH_AMP*N/2)^2)   (skipped within 2 % of it)
//  Tests per checker: tone at the target (several amplitudes and phases),
//  amplitudes just below / above the threshold, off-target tones, a far tone,
//  zero input after a tone (state cleared), square wave, noise, sparse en with
//  garbage on din, en held high while the result is computed, reset in the
//  middle of a block, one done pulse per block, done one clock wide.
//
//  Run:  iverilog -g2005 -o sim_goertzel goertzel_det.v tb_goertzel_det.v
//        vvp sim_goertzel
// ============================================================================

module goertzel_chk #(
    parameter integer ID         = 0,
    parameter real    F_TARGET   = 1000.0,
    parameter real    FS         = 8000.0,
    parameter integer N          = 64,
    parameter integer THRESH_AMP = 45,
    parameter integer DW         = 8,
    parameter integer COEF_FRAC  = 14,
    parameter integer SEED       = 1
) (
    input  wire        clk,
    output reg         finished,
    output reg  [31:0] n_checks,
    output reg  [31:0] n_errors
);

    reg          rst;
    reg          en;
    reg [DW-1:0] din;
    wire         detect;
    wire         done;
    wire [7:0]   power_out;

    goertzel_det #(
        .F_TARGET(F_TARGET), .FS(FS), .N(N), .THRESH_AMP(THRESH_AMP),
        .DW(DW), .COEF_FRAC(COEF_FRAC)
    ) dut (
        .clk(clk), .rst(rst), .en(en), .din(din),
        .detect(detect), .done(done), .power_out(power_out)
    );

    real    PI;
    real    pref;
    real    div_r;
    real    thr_r;
    real    full_half;
    real    full_pwr;
    integer out_shift;
    integer xs [0:N-1];
    integer lim;
    integer seed_v;
    integer done_count;
    reg     done_d;

    // ---------------- done monitor : exactly one clock wide ----------------
    always @(posedge clk) begin
        done_d <= done;
        if (done === 1'b1) begin
            done_count = done_count + 1;
            if (done_d === 1'b1) begin
                n_errors = n_errors + 1;
                $display("[cfg %0d] FAIL: done is longer than one clock at %0t", ID, $time);
            end
        end
    end

    // ---------------- helpers ----------------
    function integer rnd(input real v);
        begin
            if (v >= 0.0) rnd = $rtoi(v + 0.5);
            else          rnd = -$rtoi(-v + 0.5);
        end
    endfunction

    // mode 0: sine of frequency f (Hz); 1: zeros; 2: square wave (half period 3);
    // 3: uniform noise +/-amp
    task gen(input integer mode, input real f, input integer amp, input real ph);
        integer n;
        integer r;
        real    v;
        begin
            for (n = 0; n < N; n = n + 1) begin
                case (mode)
                    0: begin
                           v = amp * $sin(2.0 * PI * f * n / FS + ph);
                           r = rnd(v);
                       end
                    1: r = 0;
                    2: r = (((n / 3) % 2) == 0) ? amp : -amp;
                    default: begin
                           r = $random(seed_v);
                           r = (r & 32'h7fffffff) % (2 * amp + 1);
                           r = r - amp;
                       end
                endcase
                if (r > lim)      r = lim;
                if (r < -lim - 1) r = -lim - 1;
                xs[n] = r;
            end
        end
    endtask

    task calc_ref;
        integer n;
        real    w, xr, xi;
        begin
            w  = 2.0 * PI * F_TARGET / FS;
            xr = 0.0;
            xi = 0.0;
            for (n = 0; n < N; n = n + 1) begin
                xr = xr + xs[n] * $cos(w * n);
                xi = xi + xs[n] * $sin(w * n);
            end
            pref = xr * xr + xi * xi;
        end
    endtask

    // Feed xs[0..N-1] and check the result.
    //   gap  : clocks per sample (1 = a sample every clock)
    //   junk : 1 = keep en = 1 (din = max) while the result is computed
    task run_block(input integer gap, input integer junk);
        integer n, g, w, found, dc0, pw_i, exp_pw, diff, tol;
        real    exp_pw_r;
        reg     exp_det_b;
        begin
            calc_ref;
            dc0 = done_count;
            for (n = 0; n < N; n = n + 1) begin
                @(negedge clk);
                din = xs[n];
                en  = 1'b1;
                if (n < N - 1) begin
                    for (g = 1; g < gap; g = g + 1) begin
                        @(negedge clk);
                        en  = 1'b0;
                        din = $random(seed_v);      // garbage while en = 0
                    end
                end
            end
            found = 0;
            w     = 0;
            while (found == 0 && w < 12) begin
                @(negedge clk);
                w = w + 1;
                if (junk != 0 && w <= 5) begin
                    en  = 1'b1;
                    din = lim;
                end else begin
                    en  = 1'b0;
                    din = $random(seed_v);
                end
                if (done === 1'b1) found = 1;
            end
            // the done monitor counts at the next posedge: wait one more clock
            if (found != 0) begin
                @(negedge clk);
                en  = 1'b0;
                din = 0;
            end
            if (found == 0) begin
                n_errors = n_errors + 1;
                $display("[cfg %0d] FAIL: done never came", ID);
            end else begin
                n_checks = n_checks + 1;
                if (done_count - dc0 != 1) begin
                    n_errors = n_errors + 1;
                    $display("[cfg %0d] FAIL: %0d done pulses in one block", ID, done_count - dc0);
                end
                // power_out
                pw_i     = power_out;
                exp_pw_r = pref / div_r;
                if (exp_pw_r >= 255.0) exp_pw = 255;
                else                   exp_pw = $rtoi(exp_pw_r);
                diff = pw_i - exp_pw;
                if (diff < 0) diff = -diff;
                tol = 1 + exp_pw / 64;
                n_checks = n_checks + 1;
                if (diff > tol) begin
                    n_errors = n_errors + 1;
                    $display("[cfg %0d] FAIL power_out: got=%0d exp=%0d (P_ref=%0f)",
                             ID, pw_i, exp_pw, pref);
                end
                // detect
                if (!(thr_r > 0.0 && pref >= thr_r * 0.98 && pref <= thr_r * 1.02)) begin
                    exp_det_b = (pref >= thr_r) ? 1'b1 : 1'b0;
                    n_checks = n_checks + 1;
                    if (detect !== exp_det_b) begin
                        n_errors = n_errors + 1;
                        $display("[cfg %0d] FAIL detect: got=%b exp=%b (P_ref=%0f thr=%0f)",
                                 ID, detect, exp_det_b, pref, thr_r);
                    end
                end
            end
        end
    endtask

    // ---------------- main sequence ----------------
    integer ai, pi_i, di, n, amp;
    real    d, fo, ff;

    initial begin
        PI         = 3.14159265358979;
        seed_v     = SEED;
        lim        = (1 << (DW - 1)) - 1;
        done_count = 0;
        done_d     = 1'b0;
        n_checks   = 0;
        n_errors   = 0;
        finished   = 1'b0;

        // expected scaling and threshold, computed independently of the DUT
        full_half = (2.0 ** (DW - 1)) * N / 2.0;
        full_pwr  = full_half * full_half;
        out_shift = $rtoi($ceil($ln(full_pwr) / $ln(2.0) - 1.0e-9)) - 8;
        if (out_shift < 0) out_shift = 0;
        div_r = 2.0 ** out_shift;
        thr_r = THRESH_AMP * N / 2.0;
        thr_r = thr_r * thr_r;

        rst = 1'b1;
        en  = 1'b0;
        din = 0;
        repeat (4) @(negedge clk);
        rst = 1'b0;

        // ---- reset values
        n_checks = n_checks + 1;
        if (detect !== 1'b0 || done !== 1'b0 || power_out !== 8'd0) begin
            n_errors = n_errors + 1;
            $display("[cfg %0d] FAIL: outputs not zero after reset", ID);
        end

        // ---- A: tone at the target frequency, several amplitudes and phases
        for (ai = 0; ai < 6; ai = ai + 1) begin
            case (ai)
                0: amp = lim / 16;
                1: amp = lim / 8;
                2: amp = lim / 4;
                3: amp = lim / 2;
                4: amp = lim;
                default: amp = THRESH_AMP * 2;
            endcase
            if (amp < 1)   amp = 1;
            if (amp > lim) amp = lim;
            for (pi_i = 0; pi_i < 3; pi_i = pi_i + 1) begin
                gen(0, F_TARGET, amp, 0.7 * pi_i);
                run_block(1, 0);
            end
        end

        // ---- B: just below and just above the threshold
        amp = (THRESH_AMP * 3) / 4;
        if (amp < 1) amp = 1;
        gen(0, F_TARGET, amp, 0.3);
        run_block(1, 0);
        amp = (THRESH_AMP * 5) / 4;
        if (amp > lim) amp = lim;
        gen(0, F_TARGET, amp, 0.3);
        run_block(1, 0);

        // ---- C: tones near the target (offsets in bins of FS/N)
        for (di = 0; di < 5; di = di + 1) begin
            case (di)
                0: d = 0.25;
                1: d = 0.5;
                2: d = 1.0;
                3: d = 2.0;
                default: d = -1.0;
            endcase
            fo = F_TARGET + d * FS / N;
            if (fo > 0.0 && fo < FS / 2.0) begin
                gen(0, fo, lim / 2, d);
                run_block(1, 0);
            end
        end

        // ---- D: a tone far from the target
        if (F_TARGET < FS / 4.0) ff = F_TARGET + FS / 5.0;
        else                     ff = F_TARGET - FS / 5.0;
        gen(0, ff, lim / 2, 0.0);
        run_block(1, 0);

        // ---- E: tone block followed by an all-zero block (state must be cleared)
        gen(0, F_TARGET, lim / 2, 0.0);
        run_block(1, 0);
        gen(1, 0.0, 0, 0.0);
        run_block(1, 0);

        // ---- F: full-scale square wave and noise
        gen(2, 0.0, lim, 0.0);
        run_block(1, 0);
        for (di = 0; di < 3; di = di + 1) begin
            gen(3, 0.0, lim / 2, 0.0);
            run_block(1, 0);
        end

        // ---- G: sparse en with garbage on din while en = 0
        gen(0, F_TARGET, lim / 2, 0.0);
        run_block(3, 0);
        gen(0, ff, lim / 2, 0.0);
        run_block(4, 0);

        // ---- H: en held high while the result is computed (must be ignored)
        gen(0, F_TARGET, lim / 2, 0.0);
        run_block(1, 1);
        gen(1, 0.0, 0, 0.0);
        run_block(1, 1);

        // ---- I: reset in the middle of a block
        gen(0, F_TARGET, lim, 0.0);
        for (n = 0; n < N / 2; n = n + 1) begin
            @(negedge clk);
            din = xs[n];
            en  = 1'b1;
        end
        @(negedge clk);
        en  = 1'b0;
        rst = 1'b1;
        @(negedge clk);
        @(negedge clk);
        n_checks = n_checks + 1;
        if (detect !== 1'b0 || done !== 1'b0 || power_out !== 8'd0) begin
            n_errors = n_errors + 1;
            $display("[cfg %0d] FAIL: outputs not zero after mid-block reset", ID);
        end
        rst = 1'b0;
        gen(1, 0.0, 0, 0.0);
        run_block(1, 0);                 // zero block: state must be clean
        gen(0, F_TARGET, lim / 2, 0.0);
        run_block(1, 0);                 // then a normal tone block

        repeat (5) @(negedge clk);
        $display("[cfg %0d] F_TARGET=%0f FS=%0f N=%0d THRESH_AMP=%0d DW=%0d : %0d checks, %0d errors",
                 ID, F_TARGET, FS, N, THRESH_AMP, DW, n_checks, n_errors);
        finished = 1'b1;
    end

endmodule


// ============================================================================
//  top level
// ============================================================================
module tb_goertzel_det;

    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;                 // 100 MHz

    wire [9:0]   fin_all;
    wire [319:0] chk_all;
    wire [319:0] err_all;

    // cfg 0..3 : the four tones of the first version
    goertzel_chk #(.ID(0), .F_TARGET(500.0),  .FS(8000.0), .N(64), .THRESH_AMP(45), .DW(8), .SEED(11))
        u0 (.clk(clk), .finished(fin_all[0]), .n_checks(chk_all[31:0]),    .n_errors(err_all[31:0]));
    goertzel_chk #(.ID(1), .F_TARGET(1000.0), .FS(8000.0), .N(64), .THRESH_AMP(45), .DW(8), .SEED(12))
        u1 (.clk(clk), .finished(fin_all[1]), .n_checks(chk_all[63:32]),   .n_errors(err_all[63:32]));
    goertzel_chk #(.ID(2), .F_TARGET(1500.0), .FS(8000.0), .N(64), .THRESH_AMP(45), .DW(8), .SEED(13))
        u2 (.clk(clk), .finished(fin_all[2]), .n_checks(chk_all[95:64]),   .n_errors(err_all[95:64]));
    goertzel_chk #(.ID(3), .F_TARGET(2000.0), .FS(8000.0), .N(64), .THRESH_AMP(45), .DW(8), .SEED(14))
        u3 (.clk(clk), .finished(fin_all[3]), .n_checks(chk_all[127:96]),  .n_errors(err_all[127:96]));
    // cfg 4..9 : arbitrary settings
    goertzel_chk #(.ID(4), .F_TARGET(1234.0), .FS(10000.0), .N(100), .THRESH_AMP(40), .DW(8), .SEED(15))
        u4 (.clk(clk), .finished(fin_all[4]), .n_checks(chk_all[159:128]), .n_errors(err_all[159:128]));
    goertzel_chk #(.ID(5), .F_TARGET(50.0),   .FS(1000.0),  .N(50),  .THRESH_AMP(30), .DW(8), .SEED(16))
        u5 (.clk(clk), .finished(fin_all[5]), .n_checks(chk_all[191:160]), .n_errors(err_all[191:160]));
    goertzel_chk #(.ID(6), .F_TARGET(1000.0), .FS(48000.0), .N(128), .THRESH_AMP(400), .DW(12), .SEED(17))
        u6 (.clk(clk), .finished(fin_all[6]), .n_checks(chk_all[223:192]), .n_errors(err_all[223:192]));
    goertzel_chk #(.ID(7), .F_TARGET(997.5),  .FS(8000.0),  .N(205), .THRESH_AMP(30), .DW(8), .SEED(18))
        u7 (.clk(clk), .finished(fin_all[7]), .n_checks(chk_all[255:224]), .n_errors(err_all[255:224]));
    goertzel_chk #(.ID(8), .F_TARGET(100.0),  .FS(8000.0),  .N(64),  .THRESH_AMP(20), .DW(8), .SEED(19))
        u8 (.clk(clk), .finished(fin_all[8]), .n_checks(chk_all[287:256]), .n_errors(err_all[287:256]));
    goertzel_chk #(.ID(9), .F_TARGET(3800.0), .FS(8000.0),  .N(64),  .THRESH_AMP(20), .DW(8), .SEED(20))
        u9 (.clk(clk), .finished(fin_all[9]), .n_checks(chk_all[319:288]), .n_errors(err_all[319:288]));

    integer i;
    integer total_checks;
    integer total_errors;

    initial begin
        wait (fin_all == 10'h3FF);
        #100;
        total_checks = 0;
        total_errors = 0;
        for (i = 0; i < 10; i = i + 1) begin
            total_checks = total_checks + chk_all[32*i +: 32];
            total_errors = total_errors + err_all[32*i +: 32];
        end
        $display("--------------------------------------------------");
        $display("RESULT: %0d checks, %0d errors", total_checks, total_errors);
        if (total_errors == 0) $display("PASS");
        else                   $display("FAIL");
        $finish;
    end

    // watchdog
    initial begin
        #100000000;
        $display("TIMEOUT");
        $finish;
    end

endmodule