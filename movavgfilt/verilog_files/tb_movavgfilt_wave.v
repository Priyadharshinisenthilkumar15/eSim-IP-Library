`timescale 1ns/1ps
module tb_movavgfilt_wave;

    reg        clk = 0, rst = 1, en = 1;
    reg  [2:0] win_sel = 3'd2;
    reg  [7:0] din = 0;
    wire [7:0] dout;
    wire       valid;

    movavgfilt dut (.clk(clk), .rst(rst), .en(en), .win_sel(win_sel),
                    .din(din), .dout(dout), .valid(valid));

    always #5 clk = ~clk;

    integer idx = 0;
    integer base, noise, tmp;
    reg     tri_mode = 0;

    // noisy square wave first, noisy triangle wave later
    always @(negedge clk) begin
        if (!rst) begin
            idx   = idx + 1;
            noise = $random % 24;                      // about +/-23
            if (!tri_mode) base = idx[6] ? 190 : 60;
            else           base = idx[7] ? (255 - 2*(idx % 128)) : 2*(idx % 128);
            tmp = base + noise;
            if (tmp < 0)   tmp = 0;
            if (tmp > 255) tmp = 255;
            din <= tmp;
        end
    end

    initial begin
        $dumpfile("movavgfilt_wave.vcd");
        $dumpvars(0, tb_movavgfilt_wave);

        repeat (4) @(posedge clk);
        rst = 0;

        // square wave: window 4, 8, 32
        win_sel = 3'd2;  repeat (512) @(posedge clk);
        win_sel = 3'd3;  repeat (512) @(posedge clk);
        win_sel = 3'd5;  repeat (512) @(posedge clk);

        // triangle wave: window 4, 16
        tri_mode = 1;
        win_sel = 3'd2;  repeat (512) @(posedge clk);
        win_sel = 3'd4;  repeat (512) @(posedge clk);

        $finish;
    end

endmodule