// =============================================================================
// sram_ctrl.v
// Asynchronous SRAM controller with programmable read/write sequencing
//
// Single RTL file for BOTH:  (1) Icarus Verilog / GTKWave verification
//                            (2) eSim NgVeri conversion
//
// NgVeri-friendly choices:
//   * plain Verilog-2001, one module, no parameters (fixed 6-bit address,
//     8-bit data), no inout (bidirectional bus is split into dq_out/oe/dq_in)
//   * flat scalar / vector ports, synchronous active-high reset, posedge clk
//   * every SRAM-side output is a register (glitch-free strobes)
//   * no initial blocks, no $display / $finish, no `timescale in the RTL
//
// User side (clocked):
//   req       : 1-clock request, accepted only while busy = 0
//   wr        : 1 = write, 0 = read
//   addr[5:0], wdata[7:0]
//   cfg_setup[1:0] : setup clocks  = cfg_setup + 1  (address valid -> strobe low)
//   cfg_pulse[1:0] : strobe clocks = cfg_pulse + 1  (WE# or OE# low width)
//   cfg_rec[1:0]   : recover clocks = cfg_rec + 1   (bus released, CE# high)
//   busy      : high from request accept until done
//   done      : 1-clock pulse when the access has finished
//   rvalid    : 1-clock pulse with done for a read; rdata holds the read value
//
// SRAM side (all control strobes active-low):
//   sram_addr[5:0], sram_dq_out[7:0], sram_dq_oe, sram_dq_in[7:0],
//   sram_cen, sram_wen, sram_oen
//   (join dq_out / dq_oe / dq_in to the memory's bidirectional data bus outside)
//
// FSM:  IDLE -> SETUP -> STROBE -> HOLD -> RECOVER -> DONE -> IDLE
//   write: dq_oe=1 from SETUP through HOLD, WE# low for the STROBE state,
//          data/address held for one extra clock (HOLD) after WE# rises
//   read : OE# low for the STROBE state, sram_dq_in captured on its last clock
//   dq_oe never overlaps OE# low (bus turnaround is guaranteed)
// =============================================================================
module sram_ctrl (
    input             clk,
    input             rst,
    // user request side
    input             req,
    input             wr,
    input      [5:0]  addr,
    input      [7:0]  wdata,
    input      [1:0]  cfg_setup,
    input      [1:0]  cfg_pulse,
    input      [1:0]  cfg_rec,
    output reg        busy,
    output reg        done,
    output reg        rvalid,
    output reg [7:0]  rdata,
    // SRAM side
    output reg [5:0]  sram_addr,
    output reg [7:0]  sram_dq_out,
    output reg        sram_dq_oe,
    input      [7:0]  sram_dq_in,
    output reg        sram_cen,
    output reg        sram_wen,
    output reg        sram_oen
);

    localparam [2:0] S_IDLE    = 3'd0;
    localparam [2:0] S_SETUP   = 3'd1;
    localparam [2:0] S_STROBE  = 3'd2;
    localparam [2:0] S_HOLD    = 3'd3;
    localparam [2:0] S_RECOVER = 3'd4;
    localparam [2:0] S_DONE    = 3'd5;

    reg [2:0] state;
    reg [1:0] cnt;
    reg       lat_wr;

    always @(posedge clk) begin
        if (rst) begin
            state       <= S_IDLE;
            cnt         <= 2'd0;
            lat_wr      <= 1'b0;
            busy        <= 1'b0;
            done        <= 1'b0;
            rvalid      <= 1'b0;
            rdata       <= 8'd0;
            sram_addr   <= 6'd0;
            sram_dq_out <= 8'd0;
            sram_dq_oe  <= 1'b0;
            sram_cen    <= 1'b1;
            sram_wen    <= 1'b1;
            sram_oen    <= 1'b1;
        end else begin
            case (state)
                // ----------------------------------------------------------
                S_IDLE: begin
                    done   <= 1'b0;
                    rvalid <= 1'b0;
                    if (req) begin
                        lat_wr    <= wr;
                        busy      <= 1'b1;
                        sram_addr <= addr;
                        sram_cen  <= 1'b0;
                        if (wr) begin
                            sram_dq_out <= wdata;
                            sram_dq_oe  <= 1'b1;
                        end
                        cnt   <= cfg_setup;
                        state <= S_SETUP;
                    end
                end
                // ----------------------------------------------------------
                S_SETUP: begin
                    if (cnt == 2'd0) begin
                        if (lat_wr) sram_wen <= 1'b0;
                        else        sram_oen <= 1'b0;
                        cnt   <= cfg_pulse;
                        state <= S_STROBE;
                    end else begin
                        cnt <= cnt - 2'd1;
                    end
                end
                // ----------------------------------------------------------
                S_STROBE: begin
                    if (cnt == 2'd0) begin
                        if (!lat_wr) rdata <= sram_dq_in;   // capture on last strobe clock
                        sram_wen <= 1'b1;
                        sram_oen <= 1'b1;
                        state    <= S_HOLD;
                    end else begin
                        cnt <= cnt - 2'd1;
                    end
                end
                // ----------------------------------------------------------
                S_HOLD: begin                      // address/data held after strobe
                    sram_cen   <= 1'b1;
                    sram_dq_oe <= 1'b0;            // release the bus (turnaround)
                    cnt        <= cfg_rec;
                    state      <= S_RECOVER;
                end
                // ----------------------------------------------------------
                S_RECOVER: begin
                    if (cnt == 2'd0) begin
                        state <= S_DONE;
                    end else begin
                        cnt <= cnt - 2'd1;
                    end
                end
                // ----------------------------------------------------------
                S_DONE: begin
                    done   <= 1'b1;
                    rvalid <= ~lat_wr;
                    busy   <= 1'b0;
                    state  <= S_IDLE;
                end
                // ----------------------------------------------------------
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule