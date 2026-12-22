# rms_est – Digital RMS Estimator

## Description

An 8-bit streaming RMS estimator implemented in Verilog. It centres unsigned samples around 128, accumulates their squared magnitudes over non-overlapping windows of 256 samples, and computes an integer square root. Sampling continues during square-root computation. The mean-square value is internal; there is no separate power output.

## Block Diagram

![RMS estimator architecture](images/Block_Diagram.png)

## Ports

| Port | Direction | Width | Description |
|---|---|---:|---|
| clk | Input | 1 | System clock |
| rst | Input | 1 | Active-high synchronous reset |
| x | Input | 8 | Unsigned input sample |
| rms | Output | 8 | Integer RMS result |
| valid | Output | 1 | Result-valid pulse lasting one clock |

## Working Principle

1. Subtract 128 from each input sample and calculate its absolute magnitude.
2. Square the magnitude and add it to the 23-bit accumulator.
3. When the 8-bit sample counter reaches 255, include the current sample in the sum and latch bits [22:8] as the integer mean square. Clear the accumulator and initialise root=0, mask=0x80 and busy=1.
4. On each of the next eight clock edges, form trial = root OR mask. Accept the trial if trial squared is no greater than the latched mean square. Shift the mask right by one bit.
5. When mask=1, publish the accepted root to rms, assert valid and clear busy. The output remains held until the next result; valid defaults to zero each non-reset cycle.
6. Accumulate the next window concurrently with square-root processing. Reset clears all registers.

The result is floor(sqrt(sum((x-128)^2)/256)). Integer truncation is intentional.

## Verification

The self-checking testbench uses a 10 ns clock period and an independent integer square-root reference. It checks the following expected results:

| Test | Input pattern | Expected RMS |
|---|---|---:|
| 0 | Constant 128 | 0 |
| 1 | Constant 129 | 1 |
| 2 | Constant 0 | 128 |
| 3 | Constant 255 | 127 |
| 4 | Alternating 0 and 255 | 127 |
| 5 | Ramp 0 to 255 | 73 |
| 6 | (37*i+11) modulo 256 | 73 |
| 7 | Consecutive windows: constant 255; then eight zeros and 248 samples of 129 | 127, 22 |

These are theoretical reference values, not independently measured simulation results.

To run the RTL testbench with Icarus Verilog, from `verilog_files`:

```sh
iverilog -g2012 -s tb_rms_est -o rms_sim rms_est.v tb_rms_est.v
vvp rms_sim
```

The testbench generates `rms_est.vcd` for waveform inspection.

## Project Organisation

- `esim_test_ckt_project_files/`: eSim test circuit project files.
- `verilog_files/`: RTL source and self-checking testbench.
- `images/`: block diagram and simulation plots.

## Applications

Digital signal amplitude measurement, AC signal monitoring and FPGA-based signal processing.
