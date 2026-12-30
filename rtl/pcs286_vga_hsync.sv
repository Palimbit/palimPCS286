// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Analogue-VGA presentation adapter, not a PVGA1A register/timing model.
// Rephase divided-text retrace and, on MiSTer, the standard full-rate text
// pulse when its back porch is shorter than the standby raster's porch.
// Keep pulse width, polarity, line period and RGB unchanged.
`timescale 1ns/1ps
module pcs286_vga_hsync #(parameter CENTER_80=0)(
 input wire clk,reset_n,enabled,
 input wire [199:0] crtc,input wire [7:0] misc,pr2,
 input wire [5:0] seq_clocking,input wire [11:0] x,
 input wire native_hsync,output wire hsync,
 output wire adjusted
);
 wire [3:0] dots=pr2[4:3]==1?4'd7:pr2[4:3]==2?4'd9:
                  pr2[4:3]==3?4'd10:seq_clocking[0]?4'd8:4'd9;
 wire [9:0] total_chars={2'b0,crtc[7:0]}+10'd5;
 wire [9:0] display_chars={2'b0,crtc[15:8]}+10'd1;
 wire [9:0] start_chars={2'b0,crtc[4*8+:8]};
 wire [4:0] width_low=crtc[5*8+:5]-crtc[4*8+:5];
 wire [9:0] linear_end=start_chars+{5'b0,width_low};
 wire [9:0] raw_end=linear_end>total_chars?{5'b0,crtc[5*8+:5]}:linear_end;
 wire [9:0] delay_chars={8'b0,crtc[5*8+5+:2]};
 wire [9:0] delayed_start=start_chars+delay_chars,delayed_end=raw_end+delay_chars;
 wire [9:0] normalized_start=delayed_start>=total_chars?delayed_start-total_chars:delayed_start;
 wire [9:0] normalized_end=delayed_end>=total_chars?delayed_end-total_chars:delayed_end;
 wire [9:0] pulse_chars=normalized_end>normalized_start?normalized_end-normalized_start:
                                    total_chars-normalized_start+normalized_end;
 wire center_80=CENTER_80 && !seq_clocking[3] && dots==9 && total_chars==100 &&
                display_chars==80 && pulse_chars==12;
 // Six nine-dot characters match the 54-clock MiSTer standby back porch.
 // Keep the existing 36-clock target in divided text.
 wire [9:0] back_chars=center_80?10'd6:seq_clocking[3]?10'd2:10'd4;
 wire valid=total_chars>display_chars && start_chars<total_chars && width_low!=0 &&
            normalized_start<total_chars && normalized_end<total_chars;
 wire unsafe_phase=normalized_end<=normalized_start || normalized_start<display_chars ||
                                                    normalized_end>total_chars-back_chars;
 wire enough_blank=total_chars-display_chars>pulse_chars+back_chars;
 wire [9:0] end_chars=total_chars-back_chars;
 wire [9:0] begin_chars=end_chars-pulse_chars;
 reg use_adapter=0,negative=1;reg [11:0] begin_pixel=0,end_pixel=0;
 always @(posedge clk)begin
  if(!reset_n)begin use_adapter<=0;negative<=1;begin_pixel<=0;end_pixel<=0;end
  else begin
   use_adapter<=enabled&&(seq_clocking[3]||center_80)&&valid&&unsafe_phase&&enough_blank;
   negative<=misc[6];begin_pixel<=12'(begin_chars)*12'(dots);end_pixel<=12'(end_chars)*12'(dots);
  end
 end
 assign adjusted=reset_n&&enabled&&use_adapter;
 assign hsync=adjusted?((x>=begin_pixel&&x<end_pixel)^negative):native_hsync;
endmodule
// Horizontal sync early by ADVANCE pixels, for the graphics modes. The chip
// takes sync and picture from the same counter, without the latency of the
// pixels on the card, so the programmed back porch reaches the connector 16
// pixels short (none is left in the 320x200 EGA mode). The stage measures the
// line between two leading edges of the native pulse and starts the next one
// early; width, period and polarity stay those of the chip. Until two equal
// lines have been seen, and whenever a line changes, the native pulse passes.
module pcs286_hsync_advance #(parameter integer ADVANCE=16)(
 input wire clk,reset_n,enabled,pixel_ce,negative,native_hsync,
 output wire hsync,output wire locked
);
 localparam [11:0] A=ADVANCE;
 wire pulse=native_hsync^negative;
 reg pulse_q=0,early=0,seen=0,good=0;reg [11:0] count=0,period=0,width=0;
 wire lead=pulse&&!pulse_q;
 // count is the pixel of the line, 0 at the leading edge.
 wire [11:0] here=lead?12'd0:count;
 wire same=seen&&count==period;
 always @(posedge clk)begin
  if(!reset_n||!enabled)begin pulse_q<=0;early<=0;seen<=0;good<=0;count<=0;period<=0;width<=0;end
  else if(pixel_ce)begin
   pulse_q<=pulse;count<=here+12'd1;
   if(lead)begin period<=count;seen<=1;good<=same&&width>A&&period>width+A;end
   else if(count==12'hfff||good&&count>=period)begin good<=0;seen<=0;end
   if(!pulse&&pulse_q)begin if(width!=count)good<=0;width<=count;end
   early<=here+12'd1>=period-A||here+12'd1<width-A;
  end
 end
 assign locked=good;
 assign hsync=good?early^negative:native_hsync;
endmodule
