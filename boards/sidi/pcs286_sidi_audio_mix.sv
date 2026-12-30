// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The audio pin of the SiDi: a first-order sigma-delta of a card's output (its
// FM plus its digitized voice) plus the speaker. The gain multiplies the sum of
// the two, so the balance the card's own mixer gives them is kept. gain 0, 1, 2
// is 2 to the power SHIFT0, SHIFT1, SHIFT2 over the pin's full scale, and the
// speaker 1/8, 3/16 or 1/4 of it. Each sum saturates. With no sound the pin is
// at half its range whatever the gain. cd is the audio of a disc: 1/4, 1/2 or
// all of its range. drives is the sound of the drives, 32 steps each: its gain is
// its own.
`timescale 1ns/1ps
module pcs286_sidi_audio_mix #(parameter integer SHIFT0=0,SHIFT1=1,SHIFT2=2)(input wire clk,input wire [1:0] gain,input wire signed [15:0] fm,voice,cd,input wire speaker,input wire signed [10:0] drives,output wire audio);
 wire signed [16:0] both=fm+voice;
 wire signed [20:0] whole=both;
 wire signed [20:0] wide=gain[1]?whole<<<SHIFT2:gain[0]?whole<<<SHIFT1:whole<<<SHIFT0;
 wire signed [15:0] loud=(wide>21'sd32767) ? 16'sh7fff : (wide<-21'sd32768) ? 16'sh8000 : wide[15:0];
 wire [14:0] click=!speaker?15'h0000:gain[1]?15'h4000:gain[0]?15'h3000:15'h2000;
 wire signed [15:0] disc=gain[1]?cd:gain[0]?cd>>>1:cd>>>2;
 wire signed [16:0] near=$signed({2'b00,click})+$signed({{1{drives[10]}},drives,5'b0});
 wire signed [17:0] total=loud+near+disc;
 wire [15:0] level=(total>18'sd32767) ? 16'hffff : (total<-18'sd32768) ? 16'h0000 : {!total[15],total[14:0]};
 reg [16:0] sum=0;
 always @(posedge clk)sum<={1'b0,sum[15:0]}+{1'b0,level};
 assign audio=sum[16];
endmodule
