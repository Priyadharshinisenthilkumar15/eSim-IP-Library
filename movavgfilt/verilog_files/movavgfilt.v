// Configurable Moving Average Filter
// rst is synchronous and active high
// win_sel: 0->1, 1->2, 2->4, 3->8, 4->16, 5->32 (6 and 7 clamp to 32)
// valid is 1 when the window is completely filled
module movavgfilt (
    input clk,
    input rst,
    input en,
    input [2:0] win_sel,
    input [7:0] din,
    output reg [7:0] dout,
    output reg valid
);

    wire [2:0] sel = (win_sel > 3'd5) ? 3'd5 : win_sel;
    wire [5:0] n   = 6'd1 << sel;

    reg [7:0]  sr [0:31];
    reg [12:0] sum;
    reg [5:0]  cnt;
    reg [2:0]  sel_q;

    wire [7:0]  oldest   = sr[n - 6'd1];
    wire [12:0] sum_next = sum + {5'b0, din} - {5'b0, oldest};
    wire [5:0]  cnt_next = (cnt == 6'd32) ? cnt : cnt + 6'd1;

    integer i;

    always @(posedge clk) begin
        if (rst || (sel != sel_q)) begin
            sel_q <= sel;
            sum   <= 13'd0;
            cnt   <= 6'd0;
            dout  <= 8'd0;
            valid <= 1'b0;
            for (i = 0; i < 32; i = i + 1)
                sr[i] <= 8'd0;
        end else if (en) begin
            sum   <= sum_next;
            cnt   <= cnt_next;
            dout  <= sum_next >> sel;
            valid <= (cnt_next >= n);
            sr[0] <= din;
            for (i = 1; i < 32; i = i + 1)
                sr[i] <= sr[i-1];
        end
    end

endmodule