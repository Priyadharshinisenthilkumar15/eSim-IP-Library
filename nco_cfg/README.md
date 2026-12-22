# nco_cfg – Configurable Numerically Controlled Oscillator (NCO)

## Description

This Verilog IP implements a configurable numerically controlled oscillator using a phase accumulator and a quarter-wave sine lookup table. A 16-bit frequency control word controls the output frequency. The design provides an 8-bit offset-binary sine output, a square wave and an accumulator overflow indication. The accumulator width is parameterised and defaults to 24 bits.

## Block Diagram

![NCO Block Diagram](images/block_diagram.png)

## Ports

| Port | Direction | Width | Description |
| --- | --- | --- | --- |
| clk | Input | 1 | System clock |
| rst | Input | 1 | Active-high synchronous reset |
| en | Input | 1 | Enable |
| fcw | Input | 16 | Frequency control word |
| sine | Output | 8 | Offset-binary sine samples; 128 represents zero |
| square | Output | 1 | Phase accumulator MSB |
| pulse | Output | 1 | Registered accumulator carry |

## Working Principle

On each enabled rising clock edge, the frequency control word is added to the phase accumulator. The upper six phase bits select one of 64 phase positions. Quadrant decoding and a mirrored index address a 17-entry quarter-wave amplitude table. The registered sine output uses the phase before the accumulator update. The square output is the accumulator MSB, and the pulse register captures the carry from the phase addition. When disabled, the sequential registers retain their values, including pulse. Reset clears the accumulator and pulse and sets sine to 128.

The nominal output frequency while continuously enabled is `f_out = fcw * f_clk / 2^ACC_W`. The implementation requires ACC_W >= 16.

## Verification

The supplied `nco_cfg_tb.v` testbench uses a 100 MHz clock and checks overflow pulse spacing, square output after wrap, sine output range and sine hold during disable.

| FCW | Expected frequency |
| --- | ---: |
| 0x4000 | 97.65625 kHz |
| 0x8000 | 195.3125 kHz |
| 0x1000 | 24.4140625 kHz |

To run the standalone Verilog testbench with Icarus Verilog:

```sh
iverilog -g2012 -s nco_cfg_tb -o nco_sim nco_cfg.v nco_cfg_tb.v
vvp nco_sim
```

The testbench generates `nco_cfg.vcd` for waveform inspection.

## eSim Test Circuit

Open the supplied eSim project and schematic using eSim. The project requires the corresponding NgVeri model and any referenced simulation dependencies.

## Applications

- Digital waveform generation
- Direct digital synthesis
- Programmable frequency generation
- Mixed-signal signal processing
