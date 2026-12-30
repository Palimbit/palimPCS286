// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Memories of JTOPL with COMPACT. Their outputs are those of the shift
// registers they stand for from a few clk cycles after a cenop pulse on:
// two with COMPACT=1 and five with COMPACT=2, so the pulses have to be
// at least three and eight clk cycles apart.
`timescale 1ns/1ps

// COMPACT=1. The two last results of each channel, which the operator uses
// as feedback. The three groups of three channels turn together, one place
// per cenop; only the word of the channel in the slot is read, and written
// when its second operator has its result.
module jtopl_compact_prev #(parameter PW=26)(
    input               clk,
    input               cenop,
    input      [1:0]    group,
    input               update,
    input      [PW-1:0] din,
    output reg [PW-1:0] prev
);
(* ramstyle = "no_rw_check" *) reg [PW-1:0] words[0:15];
reg [1:0] place;
wire [3:0] address = { group, place };
integer i;
initial begin
    place = 0;
    prev  = 0;
    for( i=0; i<16; i=i+1 ) words[i] = 0;
end
always @(posedge clk) begin
    if( cenop ) place <= place==2'd2 ? 2'd0 : place+2'd1;
    if( cenop && update ) words[address] <= din;
    prev <= words[address];
end
endmodule

// COMPACT=2. Every shift register of eighteen and of fifteen stages and the
// results of the channels in one memory of 36-bit words, four words a slot:
//   0  operator registers, key-on and envelope counter bit (18 slots)
//   1  phase and envelope state (18 slots)
//   2  envelope level (15 slots)
//   3  the two last results of the channel
// Word 0 is written in the cenop cycle and stays at the output of the
// memory. The other three are kept in registers at cenop and written in
// the next three cycles, after being read into registers for the slot.
module jtopl_compact_store(
    input           rst,
    input           clk,
    input           cenop,
    input   [33:0]  csr_din,
    output  [33:0]  csr_drop,
    input   [14:0]  eg_din,     // level, state, key-on, counter bit
    output  [14:0]  eg_drop,
    input   [18:0]  ph_din,
    output  [18:0]  ph_drop,
    input   [ 1:0]  prev_group,
    input           prev_update,
    input   [25:0]  prev_din,
    output  [25:0]  prev
);
(* ramstyle = "no_rw_check" *) reg [35:0] words[0:127];
reg [35:0] q;
reg [ 4:0] turn18, turn17;
reg [ 3:0] turn14, written;
reg [ 1:0] place;
reg [ 2:0] step;
reg        update;
reg [25:0] next_a, kept_prev;
reg [21:0] next_b, kept_b;
reg [ 9:0] next_c, kept_level;

// rst fills the registers as jtopl_sh_rst does.
wire [35:0] word0 = { eg_din[0], rst ? 35'd0 : { eg_din[1], csr_din } };
wire [21:0] word1 = rst ? { 3'b111, 19'd0 } : { eg_din[4:2], ph_din };
wire [ 9:0] word2 = rst ? 10'h3ff : eg_din[14:5];

assign csr_drop = q[33:0];
assign eg_drop  = { kept_level, kept_b[21:19], q[34], q[35] };
assign ph_drop  = kept_b[18:0];
assign prev     = kept_prev;

reg  [ 6:0] read_at, write_at;
reg  [35:0] write_word;
reg         write;
always @(*) begin
    case( step )
        3'd1:    read_at = { 2'd1, turn17 };
        3'd2:    read_at = { 2'd2, 1'b0, turn14 };
        3'd3:    read_at = { 2'd3, 1'b0, prev_group, place };
        default: read_at = { 2'd0, turn18 };
    endcase
    case( step )
        3'd1:    write_at = { 2'd3, 1'b0, written };
        3'd2:    write_at = { 2'd1, turn17 };
        3'd3:    write_at = { 2'd2, 1'b0, turn14 };
        default: write_at = { 2'd0, turn18 };
    endcase
    write_word = cenop ? word0 : { 10'd0, next_a };
    write      = cenop || step==3'd1 && update || step==3'd2 || step==3'd3;
end

integer i;
initial begin
    turn18 = 0; turn17 = 0; turn14 = 0; place = 0; step = 0; update = 0; written = 0;
    q = 0; next_a = 0; next_b = 0; next_c = 0; kept_prev = 0; kept_b = 0; kept_level = 0;
    for( i=0; i<128; i=i+1 ) words[i] = 0;
end

always @(posedge clk) begin
    if( write ) words[write_at] <= write_word;
    q <= words[read_at];
    if( cenop ) begin
        step    <= 3'd1;
        turn18  <= turn18==5'd17 ? 5'd0 : turn18+5'd1;
        turn17  <= turn17==5'd16 ? 5'd0 : turn17+5'd1;
        turn14  <= turn14==4'd13 ? 4'd0 : turn14+4'd1;
        place   <= place==2'd2 ? 2'd0 : place+2'd1;
        written <= { prev_group, place };
        update  <= prev_update;
        next_a  <= prev_din;
        next_b  <= word1;
        next_c  <= word2;
    end else begin
        if( step!=3'd0 ) step <= step==3'd5 ? 3'd0 : step+3'd1;
        next_a <= { 4'd0, next_b };
        next_b <= { 12'd0, next_c };
    end
    if( step==3'd2 ) kept_b     <= q[21:0];
    if( step==3'd3 ) kept_level <= q[ 9:0];
    if( step==3'd4 ) kept_prev  <= q[25:0];
end
endmodule
