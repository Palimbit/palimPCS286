// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The analogue output of the CD-ROM drive added to the machine's audio.
// The drive's samples are in cd_clk, held from one cd_valid to the next
// (44.1 kHz); a toggle through two flip-flops of clk tells when they can be
// taken. The sum is limited to 16 bits. mix_* is one clk behind audio_*.
`timescale 1ns/1ps
module pcs286_mister_cd_mix(
 input wire cd_clk,cd_valid,input wire signed [15:0] cd_left,cd_right,
 input wire clk,input wire signed [15:0] audio_left,audio_right,
 output reg signed [15:0] mix_left=0,mix_right=0);
 reg sample_toggle=0;
 always @(posedge cd_clk)if(cd_valid)sample_toggle<=!sample_toggle;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] sample_sync=0;
 reg sample_seen=0;reg signed [15:0] left=0,right=0;
 function automatic [15:0] limited(input signed [15:0] a,b);
  reg signed [16:0] s;
  begin s=a+b;limited=s[16]==s[15]?s[15:0]:{s[16],{15{!s[16]}}};end
 endfunction
 always @(posedge clk)begin
  sample_sync<={sample_sync[0],sample_toggle};sample_seen<=sample_sync[1];
  if(sample_sync[1]!=sample_seen)begin left<=cd_left;right<=cd_right;end
  mix_left<=limited(audio_left,left);mix_right<=limited(audio_right,right);
 end
endmodule
