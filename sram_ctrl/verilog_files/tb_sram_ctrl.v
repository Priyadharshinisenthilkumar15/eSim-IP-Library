`timescale 1ns/1ps
// Self-checking testbench for sram_ctrl.v  (Icarus Verilog + GTKWave)
// Run:  iverilog -o sram.vvp sram_ctrl.v tb_sram_ctrl.v && vvp sram.vvp
//       gtkwave tb_sram_ctrl.vcd
module tb_sram_ctrl;

    reg         clk = 0;
    reg         rst = 1;
    reg         req = 0;
    reg         wr = 0;
    reg  [5:0]  addr = 0;
    reg  [7:0]  wdata = 0;
    reg  [1:0]  cfg_setup = 0;
    reg  [1:0]  cfg_pulse = 0;
    reg  [1:0]  cfg_rec = 0;

    wire        busy, done, rvalid;
    wire [7:0]  rdata;
    wire [5:0]  sram_addr;
    wire [7:0]  sram_dq_out;
    wire        sram_dq_oe;
    wire [7:0]  sram_dq_in;
    wire        sram_cen, sram_wen, sram_oen;

    sram_ctrl dut (
        .clk(clk), .rst(rst),
        .req(req), .wr(wr), .addr(addr), .wdata(wdata),
        .cfg_setup(cfg_setup), .cfg_pulse(cfg_pulse), .cfg_rec(cfg_rec),
        .busy(busy), .done(done), .rvalid(rvalid), .rdata(rdata),
        .sram_addr(sram_addr), .sram_dq_out(sram_dq_out), .sram_dq_oe(sram_dq_oe),
        .sram_dq_in(sram_dq_in),
        .sram_cen(sram_cen), .sram_wen(sram_wen), .sram_oen(sram_oen)
    );

    always #5 clk = ~clk;   // 100 MHz

    // ------------------------------------------------------------------
    // Behavioural asynchronous SRAM model (64 x 8)
    // ------------------------------------------------------------------
    reg [7:0] mem [0:63];
    integer m;
    initial for (m = 0; m < 64; m = m + 1) mem[m] = 8'hEE;

    // write on rising edge of WE# while CE# is low
    always @(posedge sram_wen)
        if (!sram_cen && sram_dq_oe) mem[sram_addr] <= sram_dq_out;

    // read: data driven while CE# and OE# are low (2 ns access time)
    assign #2 sram_dq_in = (!sram_cen && !sram_oen) ? mem[sram_addr] : 8'h00;

    // ------------------------------------------------------------------
    // Protocol monitors (sampled on every clock edge)
    // ------------------------------------------------------------------
    integer violations = 0;
    integer wen_run = 0, oen_run = 0, setup_cnt = 0;
    reg     prev_wen = 1, prev_oen = 1;
    reg [5:0] a_lat;
    reg [7:0] d_lat;
    integer strobe_checks = 0;

    wire [2:0] exp_setup = cfg_setup + 1;
    wire [2:0] exp_pulse = cfg_pulse + 1;

    always @(posedge clk) if (!rst) begin
        // 1. never both strobes low
        if (!sram_wen && !sram_oen) begin
            $display("VIOLATION %0t: WE# and OE# both low", $time); violations = violations + 1;
        end
        // 2. no bus contention: controller drives bus only when OE# is high
        if (!sram_oen && sram_dq_oe) begin
            $display("VIOLATION %0t: bus contention (OE# low while dq_oe=1)", $time); violations = violations + 1;
        end
        // 3. write strobe needs bus driven and CE# low
        if (!sram_wen && (!sram_dq_oe || sram_cen)) begin
            $display("VIOLATION %0t: WE# low without CE#/dq_oe", $time); violations = violations + 1;
        end
        // 4. read strobe needs CE# low
        if (!sram_oen && sram_cen) begin
            $display("VIOLATION %0t: OE# low without CE#", $time); violations = violations + 1;
        end

        // setup time: clocks with CE# low and strobes inactive before strobe falls
        if (!sram_cen && sram_wen && sram_oen)
            setup_cnt = setup_cnt + 1;
        if ((!sram_wen && prev_wen) || (!sram_oen && prev_oen)) begin
            strobe_checks = strobe_checks + 1;
            if (setup_cnt != exp_setup) begin
                $display("VIOLATION %0t: setup = %0d clocks, expected %0d", $time, setup_cnt, exp_setup);
                violations = violations + 1;
            end
            setup_cnt = 0;
            a_lat = sram_addr; d_lat = sram_dq_out;
        end
        if (sram_cen) setup_cnt = 0;

        // strobe widths
        if (!sram_wen) wen_run = wen_run + 1;
        else begin
            if (wen_run != 0 && wen_run != exp_pulse) begin
                $display("VIOLATION %0t: WE# width = %0d, expected %0d", $time, wen_run, exp_pulse);
                violations = violations + 1;
            end
            wen_run = 0;
        end
        if (!sram_oen) oen_run = oen_run + 1;
        else begin
            if (oen_run != 0 && oen_run != exp_pulse) begin
                $display("VIOLATION %0t: OE# width = %0d, expected %0d", $time, oen_run, exp_pulse);
                violations = violations + 1;
            end
            oen_run = 0;
        end

        // address / data stable during write strobe
        if (!sram_wen && !prev_wen) begin
            if (sram_addr !== a_lat || sram_dq_out !== d_lat) begin
                $display("VIOLATION %0t: addr/data changed during WE# low", $time);
                violations = violations + 1;
            end
        end

        prev_wen = sram_wen;
        prev_oen = sram_oen;
    end

    // ------------------------------------------------------------------
    // Access tasks
    // ------------------------------------------------------------------
    reg [7:0] got;
    integer errors = 0;

    // starts a request as soon as busy is low; returns while done is high
    task access(input w, input [5:0] a, input [7:0] d);
        begin
            while (busy) @(negedge clk);
            req = 1; wr = w; addr = a; wdata = d;
            @(negedge clk);
            req = 0;
            while (!done) @(negedge clk);
            got = rdata;
        end
    endtask

    task do_write(input [5:0] a, input [7:0] d);
        begin access(1'b1, a, d); end
    endtask

    task do_read_check(input [5:0] a, input [7:0] expv, input [255:0] tag);
        begin
            access(1'b0, a, 8'h00);
            if (!rvalid) begin
                $display("FAIL %0s: rvalid not set with done", tag); errors = errors + 1;
            end
            if (got !== expv) begin
                $display("FAIL %0s: addr %0d read 0x%02h, expected 0x%02h", tag, a, got, expv);
                errors = errors + 1;
            end
        end
    endtask

    task set_cfg(input [1:0] s, input [1:0] p, input [1:0] r);
        begin
            @(negedge clk);
            while (busy) @(negedge clk);
            cfg_setup = s; cfg_pulse = p; cfg_rec = r;
        end
    endtask

    // ------------------------------------------------------------------
    // Stimulus
    // ------------------------------------------------------------------
    integer i, n, v0;
    reg [7:0] exp_mem [0:63];

    initial begin
        $dumpfile("tb_sram_ctrl.vcd");
        $dumpvars(0, tb_sram_ctrl);

        repeat (4) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);

        // ---------- TEST 1: single write / read ----------
        $display("---- TEST 1: single write then read ----");
        set_cfg(2'd1, 2'd1, 2'd1);
        do_write(6'd5, 8'hA5);
        do_read_check(6'd5, 8'hA5, "T1");
        if (errors == 0) $display("PASS T1");

        // ---------- TEST 2: address sweep ----------
        $display("---- TEST 2: address sweep ----");
        v0 = errors;
        for (i = 0; i < 64; i = i + 1) begin
            exp_mem[i] = (i * 5 + 3) & 8'hFF;
            do_write(i[5:0], exp_mem[i]);
        end
        for (i = 0; i < 64; i = i + 1)
            do_read_check(i[5:0], exp_mem[i], "T2");
        if (errors == v0) $display("PASS T2: all 64 locations written and read back");

        // ---------- TEST 3: different timing settings ----------
        $display("---- TEST 3: timing configurations ----");
        v0 = errors;
        set_cfg(2'd0, 2'd0, 2'd0);  do_write(6'd10, 8'h11); do_read_check(6'd10, 8'h11, "T3a");
        set_cfg(2'd3, 2'd3, 2'd3);  do_write(6'd11, 8'h22); do_read_check(6'd11, 8'h22, "T3b");
        set_cfg(2'd2, 2'd0, 2'd2);  do_write(6'd12, 8'h33); do_read_check(6'd12, 8'h33, "T3c");
        set_cfg(2'd0, 2'd3, 2'd1);  do_write(6'd13, 8'h44); do_read_check(6'd13, 8'h44, "T3d");
        if (errors == v0 && violations == 0) $display("PASS T3: widths and setup match cfg on every setting");

        // ---------- TEST 4: back-to-back accesses ----------
        $display("---- TEST 4: back-to-back accesses (no idle gap) ----");
        v0 = errors;
        set_cfg(2'd0, 2'd0, 2'd0);
        for (i = 0; i < 8; i = i + 1) do_write(6'd20 + i[5:0], 8'h80 + i[7:0]);
        for (i = 0; i < 8; i = i + 1) do_read_check(6'd20 + i[5:0], 8'h80 + i[7:0], "T4");
        if (errors == v0) $display("PASS T4");

        // ---------- TEST 5: reset in the middle of an access ----------
        $display("---- TEST 5: reset during an access ----");
        v0 = errors;
        set_cfg(2'd3, 2'd1, 2'd1);
        @(negedge clk);
        req = 1; wr = 1; addr = 6'd40; wdata = 8'h5A;
        @(negedge clk);
        req = 0;
        repeat (2) @(negedge clk);       // still in setup, WE# not yet low
        rst = 1;
        @(negedge clk);
        if (sram_cen !== 1 || sram_wen !== 1 || sram_oen !== 1 || sram_dq_oe !== 0 || busy !== 0) begin
            $display("FAIL T5: outputs not idle after reset"); errors = errors + 1;
        end
        @(negedge clk);
        rst = 0;
        repeat (3) @(negedge clk);
        if (mem[40] !== 8'hEE && mem[40] !== exp_mem[40]) begin
            // location 40 was written in the sweep; it must keep its old value
        end
        if (mem[40] !== exp_mem[40]) begin
            $display("FAIL T5: interrupted write modified memory"); errors = errors + 1;
        end
        // controller still works after reset
        set_cfg(2'd1, 2'd1, 2'd1);
        do_write(6'd41, 8'hC3);
        do_read_check(6'd41, 8'hC3, "T5b");
        if (errors == v0) $display("PASS T5: reset aborts cleanly, controller recovers");

        // ---------- summary ----------
        $display("strobe sequences checked by monitor: %0d", strobe_checks);
        if (violations != 0) begin
            $display("FAIL: %0d protocol violation(s)", violations); errors = errors + 1;
        end else $display("PASS: no protocol violations");

        if (errors == 0) $display("ALL TESTS PASSED");
        else             $display("%0d TEST(S) FAILED", errors);
        repeat (5) @(negedge clk);
        $finish;
    end

endmodule