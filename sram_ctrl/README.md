# Asynchronous SRAM Controller (`sram_ctrl`)

## Description

A synchronous Verilog-2001 controller for external asynchronous SRAM,
supporting single-word read and write transactions with programmable
setup, strobe and recovery intervals. A six-state FSM and shared timing
down-counter sequence registered SRAM control signals. The split data
interface avoids an internal bidirectional port and is intended for eSim
NgVeri conversion as well as RTL simulation.

## Block Diagram

<figure>
<img src="images/block_diagram.png"
alt="SRAM controller architecture" />
<figcaption aria-hidden="true">SRAM controller architecture</figcaption>
</figure>

## Features

- Fixed 6-bit address and 8-bit data interfaces (64 addressable bytes).
- Independent 2-bit setup, strobe and recovery settings, each encoding
  1–4 clock cycles.
- One-clock hold interval after strobe deassertion.
- Active-low SRAM chip, write and output enables; registered outputs.
- Active-high synchronous reset and one-clock completion/read-valid
  pulses.
- Split data input, output and drive enable to support external bus
  turnaround.

## Port Description

| Port                                | Direction |  Width | Function                                               |
|-------------------------------------|-----------|-------:|--------------------------------------------------------|
| `clk`, `rst`                        | Input     | 1 each | Rising-edge clock, synchronous active-high reset       |
| `req`, `wr`                         | Input     | 1 each | Request; 1 = write, 0 = read                           |
| `addr`                              | Input     |      6 | Requested address                                      |
| `wdata`                             | Input     |      8 | Write data                                             |
| `cfg_setup`, `cfg_pulse`, `cfg_rec` | Input     | 2 each | Timing configuration (value + 1 clocks)                |
| `busy`, `done`, `rvalid`            | Output    | 1 each | Active transaction, completion pulse, read-valid pulse |
| `rdata`                             | Output    |      8 | Captured read data                                     |
| `sram_addr`                         | Output    |      6 | SRAM address                                           |
| `sram_dq_out`                       | Output    |      8 | SRAM write data                                        |
| `sram_dq_oe`                        | Output    |      1 | Active-high controller data drive enable               |
| `sram_dq_in`                        | Input     |      8 | SRAM read data                                         |
| `sram_cen`, `sram_wen`, `sram_oen`  | Output    | 1 each | Active-low CE#, WE#, OE#                               |

## Working Principle

| State   | Operation                                                                                    |
|---------|----------------------------------------------------------------------------------------------|
| IDLE    | Accept request, latch operation/address/write data, assert CE#, load setup count.            |
| SETUP   | Wait configured interval, assert WE# or OE#, load pulse count.                               |
| STROBE  | Maintain selected strobe; capture read data on final clock and deassert strobes.             |
| HOLD    | Hold address/write data for one clock, then release CE# and data drive; load recovery count. |
| RECOVER | Wait configured recovery interval.                                                           |
| DONE    | Deassert busy, pulse done and assert rvalid for reads; return to IDLE.                       |

Requests must be presented for one clock while idle. Keep timing
configuration stable throughout the transaction: setup is sampled on
acceptance, pulse on entry to STROBE, and recovery on entry to RECOVER.
The acceptance-to-completion latency is
`cfg_setup + cfg_pulse + cfg_rec + 5` clock periods (5–14 clocks). A new
request can be accepted on the following edge. Read data remains stored
until the next read or reset.

## Verification

The supplied self-checking testbench uses a 64 × 8 behavioural SRAM
model, a 100 MHz clock and a 2 ns simulated read access delay. It covers
single write/read, all 64 addresses, four timing configurations,
consecutive accesses, and reset during write setup followed by a
successful access. Protocol monitors check strobe exclusivity, bus
contention, chip enable, setup and strobe widths, and write address/data
stability. Recovery width is not independently measured by the monitor.
Tests are described from source; execution was not independently
verified.

Run from `verilog_files/`:

``` sh
iverilog -o sram.vvp sram_ctrl.v tb_sram_ctrl.v
vvp sram.vvp
gtkwave tb_sram_ctrl.vcd
```

## Applications and Integration

External asynchronous SRAM interfacing in FPGA and embedded systems,
memory-mapped peripherals and digital hardware prototypes. Connect the
split data signals to an external bidirectional bus or memory model.
Select clock period and timing settings according to the actual SRAM
datasheet and board delays. The controller does not implement burst
access, internal memory or a standard system bus. Reset during an active
write strobe is not guaranteed to undo a physical memory write; the
supplied reset test interrupts setup before WE# is asserted.

## Directory Structure

``` text
sram_ctrl/
├── README.md
├── images/
│   └── block_diagram.png
├── esim_test_ckt_project_files/
└── verilog_files/
    ├── sram_ctrl.v
    └── tb_sram_ctrl.v
```
