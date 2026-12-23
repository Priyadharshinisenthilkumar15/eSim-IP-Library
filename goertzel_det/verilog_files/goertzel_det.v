`timescale 1ns/1ps
// ============================================================================
//  goertzel_det : Goertzel tone detector for ANY target frequency
//
//  The user sets the target frequency and the threshold in the parameters
//  below (edit the defaults, or override them when instantiating):
//
//      F_TARGET    target frequency in Hz                      (default 1000.0)
//      FS          rate at which samples arrive, in Hz         (default 8000.0)
//      N           samples per block                           (default 64)
//      THRESH_AMP  smallest tone amplitude (in input LSBs)
//                  that must be reported as "detected"         (default 45)
//      DW          width of the signed input sample din        (default 8)
//      COEF_FRAC   fractional bits of the coefficient          (default 14)
//
//  Example:  goertzel_det #(.F_TARGET(1234.0), .FS(10000.0), .N(100),
//                               .THRESH_AMP(40)) u0 (...);
//
//  How the parameters are used
//   - Coefficient  = 2*cos(2*pi*F_TARGET/FS), computed at elaboration and
//                    stored as a signed integer in Q2.COEF_FRAC.
//   - Threshold    : a tone of amplitude A exactly at F_TARGET gives a block
//                    power of about (A*N/2)^2, so the power threshold is
//                    (THRESH_AMP*N/2)^2.  Choose THRESH_AMP a little below the
//                    weakest tone you want to detect.
//   - power_out    = block power scaled so that a full-scale tone gives about
//                    128..255 (saturates at 255); the shift is derived from
//                    N and DW.
//
//  Ports (same data interface for every configuration)
//      clk, rst (sync, active high), en (sample strobe), din (signed sample)
//      detect (held), done (1-clock pulse, result valid), power_out[7:0] (held)
//
//  Timing: samples are taken when en = 1.  After the N-th sample the result
//  is computed in 5 clocks (one shared multiplier), then done pulses.  Samples
//  offered during these 5 clocks are ignored.
//
//  Guidelines
//   - 0 < F_TARGET < FS/2; stay between about 2% and 48% of FS for best
//     accuracy (very close to 0 or FS/2 the mirror image disturbs the result).
//   - N >= 16 and DW >= 8 are recommended (tiny N / DW are limited by
//     fixed-point rounding).
//   - Selectivity: the detector responds to about +/- FS/N around the target;
//     a tone half a bin (FS/(2N)) away loses about 60% of its power.
//   - If your tool rejects $cos in a constant expression, replace the
//     COEFF_I line below with the integer from:
//         round( 2*cos(2*pi*F_TARGET/FS) * 2^COEF_FRAC )
//   - rst is synchronous, active high.
// ============================================================================
module goertzel_det #(
    parameter real    F_TARGET   = 1000.0,
    parameter real    FS         = 8000.0,
    parameter integer N          = 64,
    parameter integer THRESH_AMP = 45,
    parameter integer DW         = 8,
    parameter integer COEF_FRAC  = 14
) (
    input  wire          clk,
    input  wire          rst,
    input  wire          en,
    input  wire [DW-1:0] din,
    output reg           detect,
    output reg           done,
    output reg  [7:0]    power_out
);

    // ---------------- helper: ceil(log2(value)) ----------------
    function integer clog2;
        input [63:0] value;
        integer i;
        begin
            clog2 = 0;
            for (i = 0; i < 64; i = i + 1)
                if ((64'd1 << i) < value) clog2 = i + 1;
        end
    endfunction

    // ---------------- derived widths ----------------
    localparam integer CNT_W  = (clog2(N) < 1) ? 1 : clog2(N);  // sample counter
    localparam integer COEF_W = COEF_FRAC + 2;                  // signed Q2.COEF_FRAC
    localparam integer S_W    = DW + 2*CNT_W;                   // resonator state
    localparam integer TMP_W  = S_W + 1;                        // (coeff*s1) >> COEF_FRAC
    localparam integer M_W    = (TMP_W > COEF_W) ? TMP_W : COEF_W;  // multiplier operands
    localparam integer ACC_W  = 2*M_W + 2;                      // power accumulator

    // ---------------- coefficient: 2*cos(2*pi*F_TARGET/FS) in Q2.COEF_FRAC -------------
    localparam real    PI      = 3.14159265358979323846;
    localparam real    COEF_R  = 2.0 * $cos(2.0 * PI * F_TARGET / FS);
    localparam integer COEFF_I = $rtoi(COEF_R * (1 << COEF_FRAC) + ((COEF_R >= 0.0) ? 0.5 : -0.5));
    localparam signed [COEF_W-1:0] COEFF = COEFF_I;

    // ---------------- threshold: (THRESH_AMP*N/2)^2 ----------------
    localparam [63:0] THR_HALF = THRESH_AMP * N;                 // THRESH_AMP*N
    localparam [63:0] THRESH_P = (THR_HALF * THR_HALF) / 4;      // (THRESH_AMP*N/2)^2
    localparam signed [ACC_W-1:0] THRESH_V = THRESH_P;

    // ---------------- power_out scaling ----------------
    // full-scale tone power = (2^(DW-1) * N / 2)^2 ; keep its top 8 bits
    localparam [63:0] FULL_HALF  = ((64'd1 << (DW-1)) * N) / 2;
    localparam [63:0] FULL_PWR   = FULL_HALF * FULL_HALF;
    localparam integer FULL_BITS = clog2(FULL_PWR);
    localparam integer OUT_SHIFT = (FULL_BITS > 8) ? (FULL_BITS - 8) : 0;

    localparam [CNT_W-1:0] LAST = N - 1;

    // ---------------- states ----------------
    localparam [2:0] S_ACC = 3'd0;   // accumulate samples (resonator)
    localparam [2:0] S_P0  = 3'd1;   // acc  = s1*s1
    localparam [2:0] S_P1  = 3'd2;   // acc += s2*s2
    localparam [2:0] S_P2  = 3'd3;   // tmp  = (coeff*s1) >> COEF_FRAC
    localparam [2:0] S_P3  = 3'd4;   // acc -= tmp*s2
    localparam [2:0] S_FIN = 3'd5;   // threshold compare, outputs, clear

    reg [2:0]               state;
    reg [CNT_W-1:0]         cnt;
    reg signed [S_W-1:0]    s1, s2;
    reg signed [TMP_W-1:0]  tmp;
    reg signed [ACC_W-1:0]  acc;

    // ---------------- one shared multiplier ----------------
    wire signed [M_W-1:0] s1_m  = s1;
    wire signed [M_W-1:0] s2_m  = s2;
    wire signed [M_W-1:0] tmp_m = tmp;
    wire signed [M_W-1:0] cf_m  = COEFF;

    reg signed [M_W-1:0] mul_a, mul_b;
    always @(*) begin
        case (state)
            S_P0:    begin mul_a = s1_m;  mul_b = s1_m; end
            S_P1:    begin mul_a = s2_m;  mul_b = s2_m; end
            S_P3:    begin mul_a = tmp_m; mul_b = s2_m; end
            default: begin mul_a = cf_m;  mul_b = s1_m; end   // ACC, P2
        endcase
    end
    wire signed [2*M_W-1:0] mul_y = mul_a * mul_b;

    // ---------------- resonator update: s = x + coeff*s1 - s2 ----------------
    wire signed [S_W+1:0] x_ext  = $signed(din);
    wire signed [S_W+1:0] s2_ext = s2;
    wire signed [S_W+1:0] fb     = mul_y >>> COEF_FRAC;
    wire signed [S_W+1:0] s_new  = x_ext + fb - s2_ext;

    // ---------------- output scaling ----------------
    wire                acc_neg = acc[ACC_W-1];
    wire [ACC_W-1:0]    pw_sh   = acc >> OUT_SHIFT;

    always @(posedge clk) begin
        if (rst) begin
            state     <= S_ACC;
            cnt       <= 0;
            s1        <= 0;
            s2        <= 0;
            tmp       <= 0;
            acc       <= 0;
            detect    <= 1'b0;
            done      <= 1'b0;
            power_out <= 8'd0;
        end else begin
            done <= 1'b0;
            case (state)
                S_ACC: begin
                    if (en) begin
                        s2 <= s1;
                        s1 <= s_new[S_W-1:0];
                        if (cnt == LAST) state <= S_P0;
                        else             cnt   <= cnt + 1'b1;
                    end
                end
                S_P0: begin
                    acc   <= mul_y;
                    state <= S_P1;
                end
                S_P1: begin
                    acc   <= acc + mul_y;
                    state <= S_P2;
                end
                S_P2: begin
                    tmp   <= mul_y >>> COEF_FRAC;
                    state <= S_P3;
                end
                S_P3: begin
                    acc   <= acc - mul_y;
                    state <= S_FIN;
                end
                S_FIN: begin
                    detect    <= (acc >= THRESH_V);
                    power_out <= acc_neg ? 8'd0 :
                                 (|pw_sh[ACC_W-1:8]) ? 8'd255 : pw_sh[7:0];
                    done      <= 1'b1;
                    s1        <= 0;
                    s2        <= 0;
                    cnt       <= 0;
                    state     <= S_ACC;
                end
                default: state <= S_ACC;
            endcase
        end
    end

endmodule