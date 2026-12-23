# Multi-Channel Synchronous PWM Controller with Programmable Dead-Time

**IP acronym:** `pwm_deadtime`

## Description

This digital IP generates three complementary PWM output pairs using a shared counter, independent duty settings and programmable dead-time on both transitions. Dead-time keeps both outputs low during switching transitions to help prevent overlap in external half-bridge switching circuits. The design includes synchronous reset, enable and fault control.

## Block diagram

![PWM controller architecture](images/block_diagram.png)

## Ports

| Port | Direction | Width (default) | Description |
|---|---|---:|---|
| clk | Input | 1 | System clock |
| rst_n | Input | 1 | Active-low synchronous reset |
| enable | Input | 1 | Run enable |
| fault | Input | 1 | Active-high synchronous shutdown |
| period | Input | 8 | Period in clock cycles; zero treated as one |
| duty | Input | 24 | Packed duty counts: channel 0 [7:0], channel 1 [15:8], channel 2 [23:16] |
| dead_time | Input | 4 | Blanking interval in clock cycles |
| pwm_h | Output | 3 | High-side PWM outputs |
| pwm_l | Output | 3 | Low-side PWM outputs |

## Working principle

The shared counter counts from zero to period minus one, then wraps. Each channel compares the counter with its duty count to generate raw PWM. A previous-state register detects changes in raw PWM. On either transition, both registered outputs are cleared and the dead-time counter is loaded with dead_time minus one (unless dead_time is zero). Once the countdown finishes, the complementary output pair is restored according to the raw PWM state. A new transition restarts blanking. Reset, disable or fault clears the counter and channel registers on the rising clock edge.

For stable settings, effective period P = max(period, 1), PWM frequency = f_clk/P. For 0 < duty < P, the steady-state high-side and low-side active durations are max(duty - dead_time, 0) and max(P - duty - dead_time, 0) clocks respectively. At duty zero or duty >= P, the settled output is constant and complementary. Configuration inputs are not latched at period boundaries; changes during operation can affect the current cycle. Fault shutdown is synchronous, not an asynchronous hardware safety interlock.

## RTL variants

- `verilog_files/pwm_deadtime.v`: fixed three-channel implementation without parameters or generate loops, intended for NgVeri.
- `verilog_files/pwm_deadtime1.v`: parameterized implementation (N=3, W=8, DW=4 by default).
- `verilog_files/tb_pwm_deadtime.v`: testbench for the parameterized variant.

Both RTL variants declare the same module name. Compile only one at a time. The supplied testbench uses parameter overrides and therefore requires the parameterized variant.

## Verification

The supplied testbench defines 11 cases covering normal PWM operation, zero and maximum dead-time, zero and saturated duty, pulses shorter than dead-time, measured falling-high to rising-low gaps, fault shutdown and equal-duty channel synchronisation. It also monitors high/low output overlap and generates a VCD waveform. These are source-defined tests; independent simulation results are not claimed here.

## Applications

Motor drives, half-bridge and inverter control, DC-DC converters and FPGA-based power electronics control. External gate drivers and independent protection circuitry are required for practical power-stage operation.
