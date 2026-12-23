# Configurable Streaming Moving-Average Filter (movavgfilt)

## Description

The `movavgfilt` IP is a synchronous digital moving-average filter for unsigned 8-bit streaming samples. It smooths input signals using a selectable rectangular averaging window of 1, 2, 4, 8, 16 or 32 samples. A running-sum datapath adds the incoming sample and subtracts the oldest sample in the selected window. Power-of-two window sizes allow integer division using a binary right shift. Applications include sensor signal smoothing, noise reduction and digital signal preprocessing.

## Block Diagram

![Moving-average filter RTL architecture](images/block_diagram.png)

## Interface

| Port | Direction | Width | Description |
| --- | --- | --- | --- |
| clk | Input | 1 | Rising-edge system clock |
| rst | Input | 1 | Active-high synchronous reset |
| en | Input | 1 | Sample acceptance and state update enable |
| win_sel | Input | 3 | Window size selection |
| din | Input | 8 | Unsigned input sample |
| dout | Output | 8 | Truncated unsigned moving average |
| valid | Output | 1 | Indicates that the selected window is filled |

## Window Configuration

| win_sel | Effective window size |
| --- | ---: |
| 000 | 1 |
| 001 | 2 |
| 010 | 4 |
| 011 | 8 |
| 100 | 16 |
| 101 | 32 |
| 110 | 32 |
| 111 | 32 |

## Working Principle

1. Clamp the window selector to 5 and calculate N = 2^sel.
2. Select the oldest sample from the 32-entry, 8-bit sample history at index N-1.
3. Calculate `sum_next = sum + din - oldest` using a 13-bit running sum. The maximum steady-state sum is 32 × 255 = 8160.
4. Compute `dout = sum_next >> sel`, which truncates the average toward zero.
5. On each enabled rising edge, update the sum, shift the sample history, register the output and increment the 6-bit sample counter (saturating at 32).
6. Assert `valid` when the updated sample count reaches N. During initial filling, missing samples are treated as zero and the output is not yet valid.

Reset or a change in the effective window selection clears the history, sum, counter, output and valid flag, regardless of enable. The clearing edge does not accept an input sample. Changing between raw selections 5, 6 and 7 does not flush the filter because their effective selection is identical. Otherwise, when `en` is low, all state including `dout` and `valid` holds. The valid flag is a window-filled level, not a one-cycle pulse.

## Verification

- `tb_movavgfilt.v`: self-checking reference model covering all eight selector values, constant inputs, steps, ramps, impulses, maximum values, random samples, enable stalls, effective window changes and mid-operation reset.
- `tb_movavgfilt_wave.v`: generates noisy square and triangle wave stimuli for visual comparison across window sizes. Larger windows provide stronger smoothing at the cost of slower response.

Run the testbenches separately with Icarus Verilog from the IP root:

```sh
iverilog -g2012 -s tb_movavgfilt -o movavg_test verilog_files/movavgfilt.v verilog_files/tb_movavgfilt.v
vvp movavg_test
iverilog -g2012 -s tb_movavgfilt_wave -o movavg_wave verilog_files/movavgfilt.v verilog_files/tb_movavgfilt_wave.v
vvp movavg_wave
```

The testbenches generate VCD waveform files for inspection. The functional testbench reports check and error counts and a PASS/FAIL result. Simulation results are not asserted here.

## Project Structure

```text
movavgfilt/
├── esim_test_ckt_project_files/
├── verilog_files/
│   ├── movavgfilt.v
│   ├── tb_movavgfilt.v
│   └── tb_movavgfilt_wave.v
├── images/
│   └── block_diagram.png
└── README.md
```
