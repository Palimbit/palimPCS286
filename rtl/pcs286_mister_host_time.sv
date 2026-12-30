// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The date and time of the MiSTer (RTC of hps_io) in the CPU clock.
//
// rtc: seven BCD bytes, byte 0 in bits 7:0: seconds, minutes, hours (0-23),
// day, month, year, day of the week (0 = Sunday). Bit 64 changes after each
// packet. The packet is held in the host clock and taken in the CPU clock
// two synchroniser stages after the toggle, as in pcs286_mister_mouse. The
// last one is kept through a machine reset: reset_n is only the clocks' lock.
//
// valid: a time has been received and it is a possible one, with a year from
// 2020 to 2069. A board without a clock of its own starts in 1970, which is
// not taken. busy=1 holds back a new time while the machine reads this one.
`timescale 1ns/1ps
module pcs286_mister_host_time(
 input wire host_clk,cpu_clk,reset_n,
 input wire [64:0] rtc,
 input wire busy,
 output reg valid=0,output reg [55:0] data=0
);
 (* preserve *) reg [55:0] packet_hold=0;(* preserve *) reg toggle_hold=0;
 always @(posedge host_clk)if(rtc[64]!=toggle_hold)begin packet_hold<=rtc[55:0];toggle_hold<=rtc[64];end
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] toggle_sync=0;
 reg toggle_seen=0,check=0;
 function automatic in_range(input [7:0] value,low,high);
  in_range=value[3:0]<=9&&value>=low&&value<=high;
 endfunction
 wire possible=in_range(data[7:0],8'h00,8'h59)&&in_range(data[15:8],8'h00,8'h59)&&in_range(data[23:16],8'h00,8'h23)&&
  in_range(data[31:24],8'h01,8'h31)&&in_range(data[39:32],8'h01,8'h12)&&in_range(data[47:40],8'h20,8'h69)&&data[55:48]<=6;
 always @(posedge cpu_clk)begin
  toggle_sync<={toggle_sync[0],toggle_hold};
  check<=0;
  if(reset_n&&toggle_sync[1]!=toggle_seen&&!busy)begin
   toggle_seen<=toggle_sync[1];data<=packet_hold;valid<=0;check<=1;
  end else if(check)valid<=possible;
 end
endmodule
