// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Last stage before the VGA connector of the SiDi, on the dot clock.
//
// Menu bitmap of the microcontroller over the picture: 256 by 64 pixels, each
// two dot clocks wide and two lines high, in the middle of the lit part of
// the line (visible and not border): 64 dot clocks after its first dot when
// that part is 640 dot clocks long and 104 when it is 720 (the menu goes from
// 64 to 104 at 700 and back at 659). A line with no lit part has the menu
// where the last lit one had it. Its lines are 128 to 255 of the chip's
// raster_y, taken one dot clock before the menu's first dot. Until the BIOS
// programs a mode the PVGA1A gives no raster, so the menu then has its own
// 640x400 frame on the dot clock.
//
// HSYNC leaves the connector before the dots the PVGA1A gives with it: 27 dot
// clocks before with the 28.322 MHz clock (clock_28) and 16 with the other,
// and twice that when the chip takes a dot every second clock. The pulse is
// that of the line before: its two edges are placed from the length of that
// line. Width, period and polarity are the chip's. A line whose HSYNC is low
// for less than that advance, or that has no HSYNC in 2047 dot clocks, goes
// out as the chip gives it. VSYNC and the dots are not moved.
// docs/sidi-video-sync.md.
`timescale 1ns/1ps
module pcs286_sidi_osd(input wire clk,write,input wire [10:0] address,input wire [7:0] data,input wire enabled,
 input wire video_clk,running,ce,clock_28,visible,border,hs,vs,input wire [10:0] y,input wire [15:0] rgb,
 output reg [5:0] red,green,blue,output reg hsync,vsync);
 (* ramstyle="M9K, no_rw_check" *) reg [7:0] bitmap[0:2047];
 always @(posedge clk)if(write)bitmap[address]<=data;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] show=0,run=0;
 // count: dot clocks since HSYNC fell, or since the first dot of the menu's
 // own frame. menu_at: its value at the menu's first dot. wide: the lit part
 // of the line is the long one. rows: this line has the menu; line: which of
 // its 64.
 reg [10:0] count=0,menu_at=0;reg [8:0] my=0;reg wide=0,lit_d=0,rows=0;reg [5:0] line=0;
 wire part=visible&&!border;
 wire [10:0] py=run[1]?y:{2'b0,my};
 wire [10:0] rx=count-(run[1]?menu_at:11'd64);wire [7:0] ry=py[7:0]-8'd128;
 wire window=rx[10:9]==0&&rows;
 reg [7:0] pixels;reg [2:0] row;reg overlay=0,hs_q=1,vs_q=1;reg [15:0] rgb_q=0;
 wire lit=pixels[row];
 always @(posedge video_clk)pixels<=bitmap[{line[5:3],rx[8:1]}];
 // fall_at, rise_at: where the two edges of the next line's pulse go;
 // direct: the chip's HSYNC goes out as it is.
 reg [10:0] fall_at=0,rise_at=0;reg hs_d=1,ce_d=0,direct=1;
 wire divided=!(ce&&ce_d);
 wire [11:0] early={1'b0,count}-(clock_28?(divided?12'd54:12'd27):(divided?12'd32:12'd16));
 always @(posedge video_clk)begin
  show<={show[0],enabled};run<={run[0],running};
  if(run[1])count<=hs_d&&!hs?11'd0:count+1'b1;
  else if(count==11'd799)begin count<=0;my<=my==9'd448 ? 9'd0:my+1'b1;end else count<=count+1'b1;
  lit_d<=part;
  if(&rx)begin rows<=py[10:7]==4'd1;line<=ry[6:1];end
  if(part&&!lit_d)menu_at<=count+(wide?11'd104:11'd64);
  if(!part&&lit_d)wide<=rx>=11'd596;
  hs_d<=hs;ce_d<=ce;
  if(hs_d&&!hs)fall_at<=early[10:0];
  if(!hs_d&&hs)begin rise_at<=early[10:0];direct<=early[11];end
  else if(&count)direct<=1;
  row<=line[2:0];overlay<=show[1]&&window;
  rgb_q<=run[1]&&visible?rgb:16'b0;
  if(!run[1])hs_q<=!(count>=656&&count<752);
  else if(direct)hs_q<=hs;
  else if(count==rise_at)hs_q<=1;
  else if(count==fall_at)hs_q<=0;
  vs_q<=run[1]?vs:(my>=412&&my<414);
  red<=overlay?{6{lit}}:{rgb_q[15:11],rgb_q[15]};
  green<=overlay?{6{lit}}:rgb_q[10:5];
  blue<=overlay?{lit,1'b1,{4{lit}}}:{rgb_q[4:0],rgb_q[4]};
  hsync<=hs_q;vsync<=vs_q;
 end
endmodule
