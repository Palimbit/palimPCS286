// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// MiSTer hps_io events -> scan set 2 bytes. Same clk as hps_io.
// No electrical PS/2 timing or original Olivetti keyboard timing is claimed.
module mister_key_stream (
 input wire clk, reset_n, enabled,
 input wire [10:0] ps2_key,
 output wire valid, input wire ready, output wire [7:0] data,
 output reg overflow = 0
);
 reg seen = 0;
 reg [9:0] events [0:15];
 reg [3:0] head = 0, tail = 0;
 reg [4:0] count = 0;
 reg [63:0] bytes = 0;
 reg [3:0] remaining = 0;
 wire pop = count != 0 && remaining == 0;
 wire changed = ps2_key[10] != seen;
 wire push = changed && (count < 16 || pop);
 wire [9:0] event_data = events[head];
 wire pressed = event_data[9];
 wire extended_key = event_data[8];
 wire [7:0] code = event_data[7:0];
 assign valid = reset_n && enabled && remaining != 0;
 assign data = bytes[7:0];
 always @(posedge clk) begin
  if (!reset_n || !enabled) begin
   seen <= ps2_key[10]; head <= 0; tail <= 0; count <= 0;
   bytes <= 0; remaining <= 0; overflow <= 0;
  end else begin
   if (changed) begin
    seen <= ps2_key[10];
    if (push) begin events[tail] <= ps2_key[9:0]; tail <= tail + 1'b1; end
    else overflow <= 1;
   end
   case ({push,pop})
    2'b10: count <= count + 1'b1;
    2'b01: count <= count - 1'b1;
    default: begin end
   endcase
   if (valid && ready) begin bytes <= {8'b0,bytes[63:8]}; remaining <= remaining - 1'b1; end
   if (pop) begin
    head <= head + 1'b1;
    // hps_io collapses Pause and Print Screen to special extended events.
    if (extended_key && code == 8'h77) begin
     if (pressed) begin bytes <= 64'h77f014f0e17714e1; remaining <= 8; end
    end else if (extended_key && code == 8'h7c) begin
     if (pressed) begin bytes <= 64'h000000007ce012e0; remaining <= 4; end
     else begin bytes <= 64'h000012f0e07cf0e0; remaining <= 6; end
    end else if (extended_key) begin
     if (pressed) begin bytes <= {48'b0,code,8'he0}; remaining <= 2; end
     else begin bytes <= {40'b0,code,8'hf0,8'he0}; remaining <= 3; end
    end else if (pressed) begin bytes <= {56'b0,code}; remaining <= 1; end
    else begin bytes <= {48'b0,code,8'hf0}; remaining <= 2; end
   end
  end
 end
endmodule
