# Configurable Goertzel-Based Digital Frequency Detector

`goertzel_det` detects a selected frequency in blocks of signed digital samples using a fixed-point Goertzel recurrence. A single shared signed multiplier is reused for sample processing and final power calculation, under finite-state-machine control.

## Block diagram

![Goertzel detector RTL architecture](images/Block_diagram.png)

## Parameters

| Parameter | Default | Description |
|---|---:|---|
| F_TARGET | 1000.0 | Target frequency (Hz) |
| FS | 8000.0 | Effective sample rate (Hz) |
| N | 64 | Samples per block |
| THRESH_AMP | 45 | Nominal detection amplitude in input LSBs |
| DW | 8 | Input sample width |
| COEF_FRAC | 14 | Coefficient fractional bits |

Parameters are set at elaboration, not dynamically through ports. Use a target strictly between zero and FS/2; N >= 16 and DW >= 8 are recommended by the source. Samples should be uniformly spaced at the intended effective sample rate.

## Ports

| Port | Direction | Width | Function |
|---|---|---:|---|
| clk | Input | 1 | System clock |
| rst | Input | 1 | Synchronous active-high reset |
| en | Input | 1 | Sample strobe, accepted only in S_ACC |
| din | Input | DW | Two's-complement sample (interpreted as signed internally) |
| detect | Output | 1 | Threshold comparison result, held until next result |
| done | Output | 1 | One-clock result-valid pulse |
| power_out | Output | 8 | Scaled, saturated block power, held until next result |

## Working principle

The elaboration-time coefficient is C = 2 cos(2π F_TARGET / FS), quantized to a signed Q2.COEF_FRAC integer. During accumulation, each accepted sample updates the two resonator registers:

- `s_new = x + ((COEFF * s1) >>> COEF_FRAC) - s2`
- `s2 <= s1; s1 <= s_new` (truncated to state width).

After N accepted samples, the controller computes the approximate target-frequency power `P = s1² + s2² - C*s1*s2` using the same multiplier.

| State | Operation |
|---|---|
| S_ACC | Accept enabled samples and update resonator; transition after N samples |
| S_P0 | acc = s1 × s1 |
| S_P1 | acc = acc + s2 × s2 |
| S_P2 | tmp = (COEFF × s1) >>> COEF_FRAC |
| S_P3 | acc = acc − tmp × s2 |
| S_FIN | Compare threshold, scale output, pulse done, clear s1/s2/cnt and return to S_ACC |

The threshold is `(THRESH_AMP * N)^2 / 4`. The power output is shifted right by OUT_SHIFT (derived from N and DW), clamped to zero for negative power and saturated at 255 for overflow. The default configuration uses a 6-bit sample counter, 20-bit resonator states, 16-bit coefficient, 21-bit multiplier operands and 44-bit power accumulator; OUT_SHIFT is 16.

The result is published five clock edges after the last accepted sample. Samples offered during these five cycles are ignored. Reset clears the registers and outputs. This is a block detector, not a gapless streaming filter.

## Verification

`tb_goertzel_det.v` contains ten parameter configurations, including non-power-of-two block sizes, fractional target frequencies and 12-bit samples. It compares results against an independent real-number frequency-domain reference with tolerance for quantization. Stimuli include target and off-target tones, amplitude and phase variation, noise, square waves, sparse enables, busy-cycle enables and mid-block reset.

`tb_goertzel_det_wave.v` generates five blocks for the default 1 kHz target. The following are expected values documented in the testbench, not independently measured results:

| Frequency (Hz) | Amplitude | detect | power_out |
|---:|---:|---:|---:|
| 1000 | 100 | 1 | 156 |
| 500 | 100 | 0 | 0 |
| 1000 | 20 | 0 | 6 |
| 1000 | 60 | 1 | 55 |
| 1500 | 100 | 0 | 0 |

From `verilog_files/`, run with Icarus Verilog:

```sh
iverilog -g2005 -s tb_goertzel_det -o sim goertzel_det.v tb_goertzel_det.v
vvp sim
iverilog -g2005 -s tb_goertzel_det_wave -o sim_wave goertzel_det.v tb_goertzel_det_wave.v
vvp sim_wave
gtkwave goertzel_det_wave.vcd
```

## Applications and limitations

Applications include tone detection, frequency monitoring and communication receivers. Frequency selectivity depends on FS and N; nearby tones can also trigger detection. Fixed-point rounding and finite register widths limit accuracy. Tools that do not support `$cos` in constant expressions require a precomputed integer coefficient. Synthesis compatibility and eSim project reproducibility should be verified for the target toolchain.
