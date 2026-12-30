// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// MiSTer host mouse to the PS/2 mouse movement events. hps_io's ps2_mouse is
// a standard 3-byte packet in bits 23:0 ({buttons and signs}, X, Y) and
// toggles bit 24 after each one. The packet is held in the host clock when
// the toggle changes and taken in the CPU clock two synchroniser stages after
// the toggle: the held packet does not change until the next toggle, which
// comes microseconds later. Overflow bits are not used: the movement of each
// host packet is passed as it is.
module pcs286_mister_mouse(input wire host_clk,cpu_clk,reset_n,
 input wire [24:0] ps2_mouse,
 output reg event_valid=0,output reg [2:0] event_buttons=0,output reg [8:0] event_dx=0,event_dy=0);
 (* preserve *) reg [23:0] packet_hold=0;(* preserve *) reg toggle_hold=0;
 always @(posedge host_clk)if(ps2_mouse[24]!=toggle_hold)begin packet_hold<=ps2_mouse[23:0];toggle_hold<=ps2_mouse[24];end
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] toggle_sync=0;
 reg toggle_seen=0;
 always @(posedge cpu_clk)begin
  toggle_sync<={toggle_sync[0],toggle_hold};
  event_valid<=0;
  if(!reset_n)toggle_seen<=toggle_sync[1];
  else if(toggle_sync[1]!=toggle_seen)begin
   toggle_seen<=toggle_sync[1];event_valid<=1;
   event_buttons<=packet_hold[2:0];
   event_dx<={packet_hold[4],packet_hold[15:8]};
   event_dy<={packet_hold[5],packet_hold[23:16]};
  end
 end
endmodule
