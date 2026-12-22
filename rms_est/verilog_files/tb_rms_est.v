`timescale 1ns/1ps

module tb_rms_est;

    reg        clk;
    reg        rst;
    reg  [7:0] x;

    wire [7:0] rms;
    wire       valid;

    integer pass_count;
    integer fail_count;
    integer i;
    integer mag;
    integer sum_sq;
    integer sum_a;
    integer sum_b;
    integer expected_rms;
    integer exp_a;
    integer exp_b;
    integer timeout_count;

    // Valid-pulse monitor used by the back-to-back test.
    integer valid_count;
    reg [7:0] rms_log [0:3];

    rms_est dut (
        .clk   (clk),
        .rst   (rst),
        .x     (x),
        .rms   (rms),
        .valid (valid)
    );

    // 10 ns clock period.
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Watchdog.
    initial begin
        #2000000;
        $display("FAIL: global timeout");
        $finish;
    end

    // Count valid pulses and log the rms value that came with each one.
    always @(posedge clk) begin
        if (valid === 1'b1) begin
            if (valid_count < 4)
                rms_log[valid_count] = rms;
            valid_count = valid_count + 1;
        end
    end

    // Independent reference: floor(sqrt(value)).
    function integer integer_sqrt;
        input integer value;
        integer k;
        begin
            integer_sqrt = 0;
            for (k = 0; k <= 256; k = k + 1) begin
                if ((k * k) <= value)
                    integer_sqrt = k;
            end
        end
    endfunction

    // Magnitude about the 128 centre.
    function integer centred_mag;
        input [7:0] v;
        begin
            if (v >= 8'd128)
                centred_mag = v - 128;
            else
                centred_mag = 128 - v;
        end
    endfunction

    // One test = reset, then exactly 256 samples, then wait for valid.
    task run_test;
        input integer id;
        begin
            @(negedge clk);
            rst = 1'b1;
            x   = 8'd128;

            repeat (2) @(negedge clk);
            rst = 1'b0;              // sample 0 is driven in this same time step

            sum_sq = 0;

            for (i = 0; i < 256; i = i + 1) begin
                case (id)
                    0: x = 8'd128;
                    1: x = 8'd129;
                    2: x = 8'd0;
                    3: x = 8'd255;
                    4: x = ((i % 2) == 0) ? 8'd0 : 8'd255;
                    5: x = i;
                    6: x = (i * 37 + 11) & 255;
                    default: x = 8'd128;
                endcase

                mag    = centred_mag(x);
                sum_sq = sum_sq + (mag * mag);

                @(negedge clk);      // the posedge in between captures sample i
            end

            expected_rms = integer_sqrt(sum_sq / 256);

            timeout_count = 0;
            while ((valid !== 1'b1) && (timeout_count < 12)) begin
                @(posedge clk);
                #1;
                timeout_count = timeout_count + 1;
            end

            if (valid !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("FAIL: Test %0d | TIMEOUT waiting for valid", id);
            end else if (rms !== expected_rms) begin
                fail_count = fail_count + 1;
                $display("FAIL: Test %0d | Expected=%0d | Actual=%0d | Radicand=%0d | Root=%0d",
                         id, expected_rms, rms, dut.radicand, dut.root);
            end else begin
                pass_count = pass_count + 1;
                $display("PASS: Test %0d | Expected RMS=%0d | Actual RMS=%0d",
                         id, expected_rms, rms);
            end
        end
    endtask

    // Two windows back to back with no reset between them. Window B starts
    // with 8 samples of 0 (mag 128) during window A's square-root time, so a
    // design that drops samples while computing the root will fail this test.
    task run_stream_test;
        begin
            @(negedge clk);
            rst = 1'b1;
            x   = 8'd128;

            repeat (2) @(negedge clk);
            valid_count = 0;
            rst = 1'b0;

            sum_a = 0;
            sum_b = 0;

            // Window A: 256 samples of 255.
            for (i = 0; i < 256; i = i + 1) begin
                x = 8'd255;
                mag   = centred_mag(x);
                sum_a = sum_a + (mag * mag);
                @(negedge clk);
            end

            // Window B: 8 samples of 0, then 248 samples of 129.
            for (i = 0; i < 256; i = i + 1) begin
                if (i < 8)
                    x = 8'd0;
                else
                    x = 8'd129;
                mag   = centred_mag(x);
                sum_b = sum_b + (mag * mag);
                @(negedge clk);
            end

            // Let the second root finish.
            repeat (12) @(negedge clk);

            exp_a = integer_sqrt(sum_a / 256);
            exp_b = integer_sqrt(sum_b / 256);

            if (valid_count != 2) begin
                fail_count = fail_count + 1;
                $display("FAIL: Test 7 (stream) | valid pulses=%0d, expected 2", valid_count);
            end else if ((rms_log[0] !== exp_a) || (rms_log[1] !== exp_b)) begin
                fail_count = fail_count + 1;
                $display("FAIL: Test 7 (stream) | Expected=%0d,%0d | Actual=%0d,%0d",
                         exp_a, exp_b, rms_log[0], rms_log[1]);
            end else begin
                pass_count = pass_count + 1;
                $display("PASS: Test 7 (stream) | Expected RMS=%0d,%0d | Actual RMS=%0d,%0d",
                         exp_a, exp_b, rms_log[0], rms_log[1]);
            end
        end
    endtask

    initial begin
        $dumpfile("rms_est.vcd");
        $dumpvars(0, tb_rms_est);

        pass_count  = 0;
        fail_count  = 0;
        valid_count = 0;
        rst = 1'b1;
        x   = 8'd128;

        $display("");
        $display("========================================");
        $display("     RMS IP SELF-CHECKING VERIFICATION");
        $display("========================================");

        run_test(0);
        run_test(1);
        run_test(2);
        run_test(3);
        run_test(4);
        run_test(5);
        run_test(6);
        run_stream_test;

        $display("");
        $display("========================================");
        $display("        VERIFICATION SUMMARY");
        $display("========================================");
        $display("Total tests : %0d", pass_count + fail_count);
        $display("Passed      : %0d", pass_count);
        $display("Failed      : %0d", fail_count);
        $display("========================================");

        if (fail_count == 0)
            $display("RESULT: ALL TESTS PASSED");
        else
            $display("RESULT: VERIFICATION FAILED");

        $finish;
    end

endmodule