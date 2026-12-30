// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// One channel of the machine's audio as 16-bit samples: a card's FM plus its
// digitized voice, the speaker, the sounds of the drives and a disc.
// The levels are those of the SiDi build (pcs286_sidi_audio_mix): gain 0, 1, 2
// multiplies the card by 2 to the power SHIFT0, SHIFT1, SHIFT2, gives the
// speaker 1/8, 3/16 or 1/4 of the full scale and the disc 1/4, 1/2 or all of
// its range; drives is 32 steps each at any gain. The sums saturate.
// click is the speaker after pcs86_audio_mix, without its steady part,
// 16384 from one end to the other. audio changes at most every eighth clk, so
// the framework, which takes it in its own clock when two samples in a row
// agree, always finds it still.
`timescale 1ns/1ps
module pcs286_mister_audio_mix #(parameter integer SHIFT0=1,SHIFT1=3,SHIFT2=4)(input wire clk,take,input wire [1:0] gain,
 input wire signed [15:0] fm,voice,cd,click,input wire signed [10:0] drives,output reg signed [15:0] audio=0);
 wire signed [16:0] both=fm+voice;
 wire signed [20:0] whole=both;
 wire signed [20:0] wide=gain[1]?whole<<<SHIFT2:gain[0]?whole<<<SHIFT1:whole<<<SHIFT0;
 wire signed [15:0] knock=gain[1]?click:gain[0]?click-(click>>>2):click>>>1;
 wire signed [15:0] disc=gain[1]?cd:gain[0]?cd>>>1:cd>>>2;
 reg signed [15:0] loud=0;reg signed [17:0] rest=0;
 wire signed [18:0] total=loud+rest;
 always @(posedge clk)if(take)begin
  loud<=(wide>21'sd32767) ? 16'sh7fff : (wide<-21'sd32768) ? 16'sh8000 : wide[15:0];
  rest<=knock+$signed({drives,5'b0})+disc;
  audio<=(total>19'sd32767) ? 16'sh7fff : (total<-19'sd32768) ? 16'sh8000 : total[15:0];
 end
endmodule
