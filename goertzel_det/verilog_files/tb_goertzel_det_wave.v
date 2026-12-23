`timescale 1ns/1ps
// ============================================================================
//  tb_goertzel_det_wave : waveform testbench for goertzel_det (GTKWave view)
//
//  The detector is set (with parameters) to F_TARGET = 1000 Hz, FS = 8000 Hz,
//  N = 64, THRESH_AMP = 45.  Five blocks of 64 samples, one sample per clock,
//  10 idle clocks between blocks:
//    1) 1000 Hz tone, amplitude 100              -> detect = 1, power_out = 156
//    2)  500 Hz tone, amplitude 100 (wrong tone) -> detect = 0, power_out = 0
//    3) 1000 Hz tone, amplitude 20  (too small)  -> detect = 0, power_out = 6
//    4) 1000 Hz tone, amplitude 60               -> detect = 1, power_out = 55
//    5) 1500 Hz tone, amplitude 100 (wrong tone) -> detect = 0, power_out = 0
//  To try another target change the parameters of the instance below.
//  Run:  iverilog -g2005 -o sim_wave goertzel_det.v tb_goertzel_det_wave.v
//        vvp sim_wave
//        gtkwave goertzel_det_wave.vcd
//  In GTKWave show din as signed decimal (Data Format -> Signed Decimal).
// ============================================================================
module tb_goertzel_det_wave;

    localparam real FS_HZ = 8000.0;

    reg        clk;
    reg        rst;
    reg        en;
    reg  [7:0] din;
    wire       detect;
    wire       done;
    wire [7:0] power_out;

    goertzel_det #(
        .F_TARGET(1000.0), .FS(FS_HZ), .N(64), .THRESH_AMP(45), .DW(8)
    ) dut (
        .clk(clk), .rst(rst), .en(en), .din(din),
        .detect(detect), .done(done), .power_out(power_out)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    real PI;

    function integer rnd(input real v);
        begin
            if (v >= 0.0) rnd = $rtoi(v + 0.5);
            else          rnd = -$rtoi(-v + 0.5);
        end
    endfunction

    task send_block(input real f_hz, input integer amp);
        integer n, v;
        begin
            for (n = 0; n < 64; n = n + 1) begin
                @(negedge clk);
                v   = rnd(amp * $sin(2.0 * PI * f_hz * n / FS_HZ));
                din = v;
                en  = 1'b1;
            end
            @(negedge clk);
            en  = 1'b0;
            din = 8'd0;
            repeat (10) @(negedge clk);
        end
    endtask

    always @(posedge clk)
        if (done)
            $display("t=%0t  detect=%b  power_out=%0d", $time, detect, power_out);

    initial begin
        $dumpfile("goertzel_det_wave.vcd");
        $dumpvars(0, tb_goertzel_det_wave);

        PI = 3.14159265358979;
        rst = 1'b1; en = 1'b0; din = 8'd0;
        repeat (4) @(negedge clk);
        rst = 1'b0;
        repeat (2) @(negedge clk);

        send_block(1000.0, 100);    // target tone
        send_block(500.0,  100);    // wrong tone
        send_block(1000.0, 20);     // target tone, too small
        send_block(1000.0, 60);     // target tone, above the threshold
        send_block(1500.0, 100);    // wrong tone

        repeat (5) @(negedge clk);
        $finish;
    end

endmodule