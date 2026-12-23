// =============================================================================
// matched_filter.v
// Programmable 16-tap streaming matched filter with threshold + peak detect
//
// Single RTL file for BOTH:  (1) Icarus Verilog / GTKWave verification
//                            (2) eSim NgVeri conversion
//
// NgVeri-friendly choices used here:
//   * plain Verilog-2001, one module, no parameters (fixed localparams)
//   * flat scalar / vector ports only (no arrays, structs, signed ports)
//   * synchronous active-high reset, single clock, posedge only
//   * no initial blocks, no $display / $finish, no `timescale in the RTL
//   * all arrays are internal and only accessed through for-loops
//
// Function:  y[n] = SUM_{k=0..15} x[n-k] * h[k]       (h = time-reversed template)
//   -> to detect template s[0..15] (s sent first-to-last), load h[k] = s[15-k]
//
// Ports:
//   clk, rst        : clock, synchronous active-high reset
//   in_valid        : 1 = in_data is a new sample this clock
//   in_data[7:0]    : signed 8-bit sample (two's complement)
//   coef_we         : 1 = write coef_data into tap coef_addr
//   coef_addr[3:0]  : tap index 0..15
//   coef_data[7:0]  : signed 8-bit coefficient (two's complement)
//   threshold[7:0]  : unsigned, effective threshold = threshold * 16
//   out_valid       : 1 = y_out / match_detect / peak_flag are valid
//   y_out[19:0]     : signed 20-bit correlation output (two's complement)
//   match_detect    : y_out >= threshold*16
//   peak_flag       : y_out is a local maximum AND >= threshold*16
//
// Latency: the result for input sample n appears on the outputs 4 clock edges
//   after the edge that accepts sample n+1 (one extra sample of delay is
//   needed to decide "local maximum").
// =============================================================================
module matched_filter (
    input             clk,
    input             rst,
    input             in_valid,
    input      [7:0]  in_data,
    input             coef_we,
    input      [3:0]  coef_addr,
    input      [7:0]  coef_data,
    input      [7:0]  threshold,
    output reg        out_valid,
    output reg [19:0] y_out,
    output reg        match_detect,
    output reg        peak_flag
);

    // ------------------------------------------------------------------
    // Fixed configuration (16 taps, 8-bit data/coef, 20-bit output)
    // ------------------------------------------------------------------
    // product : 8b*8b            -> 16 bit
    // sum of 4: 16b + 2 bits     -> 18 bit
    // sum of 16: 18b + 2 bits    -> 20 bit

    // ------------------------------------------------------------------
    // Storage
    // ------------------------------------------------------------------
    reg signed [7:0]  sr   [0:15];   // sample shift register, sr[0] = newest
    reg signed [7:0]  coef [0:15];   // programmable coefficients
    reg signed [15:0] prod [0:15];   // stage 1: products
    reg signed [17:0] psum [0:3];    // stage 2: partial sums of 4
    reg signed [19:0] y_raw;         // stage 3: full correlation sum

    // valid pipeline: v0 (sr updated) -> v1 (prod) -> v2 (psum) -> v3 (y_raw)
    reg v0, v1, v2, v3;

    // peak-detect history (newest -> oldest): y_raw (live), y_a, y_b
    reg signed [19:0] y_a;
    reg signed [19:0] y_b;
    reg               hist_cnt_a;    // y_a holds a real sample
    reg               hist_cnt_b;    // y_b holds a real sample

    integer i;

    // signed view of input and unsigned->signed-safe threshold
    wire signed [7:0]  in_s    = in_data;
    wire signed [19:0] thr_ext = {8'b0, threshold, 4'b0};

    // ------------------------------------------------------------------
    // Coefficient write port
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                coef[i] <= 8'sd0;
        end else if (coef_we) begin
            coef[coef_addr] <= coef_data;
        end
    end

    // ------------------------------------------------------------------
    // Stage 0: sample shift register
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                sr[i] <= 8'sd0;
            v0 <= 1'b0;
        end else begin
            v0 <= in_valid;
            if (in_valid) begin
                for (i = 15; i > 0; i = i - 1)
                    sr[i] <= sr[i-1];
                sr[0] <= in_s;
            end
        end
    end

    // ------------------------------------------------------------------
    // Stage 1: 16 multipliers
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 16; i = i + 1)
                prod[i] <= 16'sd0;
            v1 <= 1'b0;
        end else begin
            v1 <= v0;
            for (i = 0; i < 16; i = i + 1)
                prod[i] <= sr[i] * coef[i];
        end
    end

    // ------------------------------------------------------------------
    // Stage 2: four partial sums (4 products each)
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 4; i = i + 1)
                psum[i] <= 18'sd0;
            v2 <= 1'b0;
        end else begin
            v2 <= v1;
            for (i = 0; i < 4; i = i + 1)
                psum[i] <= prod[4*i] + prod[4*i+1] + prod[4*i+2] + prod[4*i+3];
        end
    end

    // ------------------------------------------------------------------
    // Stage 3: final sum
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            y_raw <= 20'sd0;
            v3    <= 1'b0;
        end else begin
            v3    <= v2;
            y_raw <= psum[0] + psum[1] + psum[2] + psum[3];
        end
    end

    // ------------------------------------------------------------------
    // Stage 4: threshold + local-maximum detection
    // Center sample = y_a, previous = y_b, next = y_raw (just arrived)
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            y_a          <= 20'sd0;
            y_b          <= 20'sd0;
            hist_cnt_a   <= 1'b0;
            hist_cnt_b   <= 1'b0;
            out_valid    <= 1'b0;
            y_out        <= 20'd0;
            match_detect <= 1'b0;
            peak_flag    <= 1'b0;
        end else begin
            out_valid <= 1'b0;
            if (v3) begin
                y_a        <= y_raw;
                y_b        <= y_a;
                hist_cnt_a <= 1'b1;
                hist_cnt_b <= hist_cnt_a;
                if (hist_cnt_a) begin
                    out_valid    <= 1'b1;
                    y_out        <= y_a;
                    match_detect <= (y_a >= thr_ext);
                    peak_flag    <= (y_a >= thr_ext) && (y_a > y_b) && (y_a >= y_raw)
                                    && hist_cnt_b;
                end
            end
        end
    end

endmodule