// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The AdLib card in a slot of the PCS 286 on the SiDi: the accesses to 388h
// and 389h go to the card and the rest go on, one access at a time. OSC/4
// for the card is three enables for each one of the timer (OSC/12). The
// audio pin is the mix of the card's output and the speaker
// (pcs286_sidi_audio_mix); volume is its gain.
`timescale 1ns/1ps
module pcs286_sidi_adlib #(parameter COMPACT=2)(
 input wire clk,reset,pit_tick,
 input wire io_valid,io_write,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire next_valid,input wire next_ready,next_rsp_valid,output wire next_rsp_ready,
 input wire [15:0] next_rdata,input wire [1:0] next_error,
 input wire speaker,input wire [1:0] volume,output wire audio);
 wire card=io_port[15:1]==15'h01c4;
 reg owner=0; // the card has the reply that is awaited
 wire card_ready,card_valid;wire [7:0] card_data;wire signed [15:0] pcm;
 always @(posedge clk)if(reset)owner<=0;else if(io_valid&&io_ready)owner<=card;
 assign next_valid=io_valid&&!card;
 assign io_ready=card?card_ready:next_ready;
 assign io_rsp_valid=owner?card_valid:next_rsp_valid;
 assign io_rdata=owner?{8'hff,card_data}:next_rdata;assign io_error=owner?2'd0:next_error;
 assign next_rsp_ready=io_rsp_ready&&!owner;
 reg [5:0] since=0;always @(posedge clk)since<=pit_tick?6'd0:since+1'b1;
 wire cen=pit_tick||since==6'd12||since==6'd26;
 pcs286_adlib_card #(.COMPACT(COMPACT)) card_slot(.clk(clk),.reset(reset),.cen(cen),.req_valid(io_valid&&card),.req_write(io_write),
  .req_address(io_port[0]),.req_wdata(io_wdata[7:0]),.req_ready(card_ready),
  .rsp_valid(card_valid),.rsp_ready(io_rsp_ready&&owner),.rsp_rdata(card_data),.pcm(pcm),.sample());
 pcs286_sidi_audio_mix mix(.clk(clk),.gain(volume),.fm(pcm),.voice(16'sd0),.cd(16'sd0),.speaker(speaker),.drives(11'sd0),.audio(audio));
endmodule
