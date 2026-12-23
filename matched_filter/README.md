# Programmable 16-Tap Streaming Matched Filter

**IP acronym:** `matched_filter`

## Description

A synchronous digital matched filter that correlates incoming signed 8-bit samples with a programmable 16-tap template. A pipelined multiply-and-sum datapath produces a signed 20-bit correlation result, with threshold-based match detection and local-maximum peak detection. Applications include preamble detection, synchronization and known-pattern detection in digital receivers.

## Block Diagram

![Matched filter architecture](images/block_diagram.png)

## Working Principle

The filter computes `y[n] = sum(x[n-k] * h[k], k=0..15)`. To detect a template transmitted in chronological order, load `h[k] = s[15-k]`.

1. Stage 0: Shift the sample history only when `in_valid` is asserted.
2. Stage 1: Compute 16 signed 8 × 8-bit products (16 bits each).
3. Stage 2: Compute four signed 18-bit partial sums of four products each.
4. Stage 3: Add the partial sums to obtain a signed 20-bit correlation result.
5. Stage 4: Compare the center correlation sample against the threshold and its neighboring valid samples. A peak requires `y_a >= threshold*16`, `y_a > y_b`, `y_a >= y_raw`, and valid history on both sides.

The valid pipeline (`v0` through `v3`) preserves sample alignment through gaps in input validity. The result for sample n appears four rising edges after acceptance of sample n+1; the additional sample is required for peak detection. With continuous valid input, throughput is one sample per clock after pipeline fill. The final sample requires a subsequent valid sample to be reported.

## Port Description

| Port | Direction | Width | Function |
|---|---|---:|---|
| clk | Input | 1 | Rising-edge clock |
| rst | Input | 1 | Synchronous active-high reset |
| in_valid | Input | 1 | Accept new sample |
| in_data | Input | 8 | Signed two's-complement sample |
| coef_we | Input | 1 | Coefficient write enable |
| coef_addr | Input | 4 | Tap address (0–15) |
| coef_data | Input | 8 | Signed two's-complement coefficient |
| threshold | Input | 8 | Unsigned threshold, scaled by 16 internally |
| out_valid | Output | 1 | Output result and flags valid |
| y_out | Output | 20 | Signed two's-complement correlation |
| match_detect | Output | 1 | Correlation meets threshold |
| peak_flag | Output | 1 | Threshold-qualified local maximum |

## Configuration and Usage

Reset clears coefficients, sample history, pipeline and output registers. Load all 16 coefficients before streaming samples. For consistent results, keep coefficients and threshold stable during a detection sequence; coefficient writes are not atomic across taps. Output data and detection flags must be interpreted only when `out_valid` is high. There is no output backpressure interface.

## Verification

The supplied self-checking testbench uses a Barker-13 sequence padded with three zeros, with sample and coefficient amplitude 16 and threshold 200 (effective threshold 3200).

| Test | Expected result |
|---|---|
| Clean Barker-13 | Peak 3328 (13 × 16 × 16), one match and one peak |
| Random noise | No match or peak |
| Input-valid gaps | One peak |
| Inverted coefficients | No match or peak for original template |
| Reset | Output validity and detection flags cleared |

Run from `verilog_files/`:

```sh
iverilog -o mf.vvp matched_filter.v tb_matched_filter.v
vvp mf.vvp
gtkwave tb_matched_filter.vcd
```

## Repository Structure

- `verilog_files/`: RTL and self-checking testbench.
- `esim_test_ckt_project_files/`: eSim test circuit project files.
- `images/`: Block diagram and simulation images.

The RTL uses fixed widths, flat ports and synchronous logic intended for NgVeri conversion. Tool compatibility and physical implementation performance are not independently established by the source alone.
