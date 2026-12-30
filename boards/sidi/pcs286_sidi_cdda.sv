// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The audio of a disc on the SiDi: from the sectors the microcontroller sends
// to two 16-bit samples at 44.1 kHz.
//
// A frame D0h of the data select carries one sector, 2352 bytes from byte 6,
// as a disc holds it: left and right words in turn, low byte first. The words
// wait in a ring of 32 KB of the SDRAM (186 ms). room, the answer to a C0h
// frame, says that one more sector fits. Each period of 44.1 kHz takes one
// pair of words from the ring; with none there, both samples are zero.
//
// enable low empties the ring, drops what arrives and answers no room, so
// that a reset of the machine silences a disc the microcontroller plays on.
// The period is CLOCKS + SIXTEENTHS/16 cycles of clk.
`timescale 1ns/1ps
module pcs286_sidi_cdda #(parameter integer CLOCKS=1088,SIXTEENTHS=7)(
 input wire clk,enable,
 input wire fw_valid,fw_sof,input wire [7:0] fw_data,
 // hold: no more bytes until the word that waits is in the SDRAM.
 output wire hold,output reg room=0,
 // One word to the ring; one pair from it, whose words come on take_valid,
 // the right one with take_right.
 output wire put_valid,input wire put_ready,output reg [13:0] put_at=0,output reg [15:0] put_data=0,
 output wire take_request,input wire take_ready,output reg [12:0] take_at=0,
 input wire take_valid,take_right,input wire [15:0] take_data,
 output reg signed [15:0] left=0,right=0);
 reg audio=0,high=0,waiting=0,wanted=0;reg [2:0] index=0;reg [7:0] low=0;
 reg [10:0] period=0;reg [3:0] part=0;
 wire [4:0] parts={1'b0,part}+5'(SIXTEENTHS);
 wire tick=period==0;
 wire [13:0] level=put_at-{take_at,1'b0};
 wire data=fw_valid&&!fw_sof&&audio&&index==6;
 assign hold=waiting;assign put_valid=waiting;assign take_request=wanted;
 always @(posedge clk)begin
  // 3B00h words and a sector (1176) are less than the ring.
  room<=enable&&level[13:8]<6'h3b;
  if(tick)begin period<=11'(CLOCKS-1)+{10'd0,parts[4]};part<=parts[3:0];end else period<=period-1'b1;
  if(fw_valid)begin
   if(fw_sof)begin audio<=fw_data==8'hd0;index<=1;high<=0;end
   else if(index!=6)index<=index+1'b1;
  end
  if(put_valid&&put_ready)begin waiting<=0;put_at<=put_at+1'b1;end
  if(data)begin
   high<=!high;low<=fw_data;
   if(high)begin put_data<={fw_data,low};waiting<=1;end
  end
  if(tick)begin if(level[13:1]!=0)wanted<=1;else begin left<=0;right<=0;end end
  if(take_request&&take_ready)begin wanted<=0;take_at<=take_at+1'b1;end
  if(take_valid)begin if(take_right)right<=take_data;else left<=take_data;end
  if(!enable)begin waiting<=0;wanted<=0;put_at<=0;take_at<=0;left<=0;right<=0;end
 end
endmodule
