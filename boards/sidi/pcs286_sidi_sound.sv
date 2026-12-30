// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// A Sound Blaster Pro 2 (CT1600) in a slot of the PCS 286 on the SiDi, at
// base 220h with DMA channel 1 (vendor/palimSoundBlasterPro2,
// sb_pro2_compact_card): the accesses to the card's ports go to the card
// and the rest go on, one access at a time. The card's ports are 220h-226h,
// 228h-22Ah, 22Ch, 22Eh and 388h-38Bh; its FM is one YM3812.
// - An access is one clk cycle of the card's read or write strobe and its
//   reply follows; the next access to the card waits sixteen cycles, so the
//   two bytes of a word reach the FM chip in two of its clocks.
// - A DACK1 cycle of a read transfer gives its byte to the card, one of a
//   write transfer takes the card's byte, a verify cycle does neither.
// - The DSP program comes in bytes (program_*) before the machine runs; the
//   DSP stays in reset until program_valid.
// - Each audio pin is the mix of its channel of the card and the speaker
//   (pcs286_sidi_audio_mix); volume is the gain of both parts of the
//   card: its mixer starts at 1/16 of the full scale.
// - cd_left and cd_right, the audio of a disc, join the mix after the card's
//   mixer: its CD volume register does not reach them. drives, the sounds of
//   the drives, is on both sides.
// The card has no microphone or line input here: its converter reads the
// middle of its range.
`timescale 1ns/1ps
module pcs286_sidi_sound #(parameter COMPACT=2)(
 input wire clk,reset,
 // What the slot has: blaster the whole card, fm its FM chip at 388h-389h
 // (alone, an AdLib card). The ports of what is not there go on.
 input wire blaster,fm,
 input wire io_valid,io_write,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire next_valid,input wire next_ready,next_rsp_valid,output wire next_rsp_ready,
 input wire [15:0] next_rdata,input wire [1:0] next_error,
 output wire drq,input wire dack_valid,input wire [1:0] dack_type,input wire [7:0] dack_wdata,
 output wire dack_done,output reg [7:0] dack_rdata,
 output wire irq,
 input wire program_write,input wire [11:0] program_address,input wire [7:0] program_data,input wire program_valid,
 input wire signed [15:0] cd_left,cd_right,input wire speaker,input wire signed [10:0] drives,input wire [1:0] volume,output wire audio_left,audio_right);
 wire selected,strobe;
 wire card=selected&&(blaster||fm&&io_port[8]&&!io_port[1]);
 wire [7:0] card_data,card_dma;
 reg owner=0,reply=0;reg [7:0] data=8'hff;reg [4:0] rest=0;
 wire card_ready=!reply&&rest==0;
 assign strobe=io_valid&&card&&card_ready;
 assign next_valid=io_valid&&!card;
 assign io_ready=card?card_ready:next_ready;
 assign io_rsp_valid=owner?reply:next_rsp_valid;
 assign io_rdata=owner?{8'hff,data}:next_rdata;assign io_error=owner?2'd0:next_error;
 assign next_rsp_ready=io_rsp_ready&&!owner;
 always @(posedge clk)
  if(reset)begin owner<=0;reply<=0;rest<=0;end
  else begin
   if(io_valid&&io_ready)owner<=card;
   if(rest!=0)rest<=rest-1'b1;
   if(strobe)begin reply<=1;data<=card_data;rest<=5'd16;end
   else if(reply&&io_rsp_ready)reply<=0;
  end
 // DMA channel 1: one strobe to the card at the start of the DACK cycle.
 reg served=0;
 wire transfer=dack_type==2'b10||dack_type==2'b01;
 wire acknowledge=dack_valid&&!served&&transfer;
 assign dack_done=dack_valid&&served;
 always @(posedge clk)begin
  served<=!reset&&dack_valid;
  if(dack_valid&&!served)dack_rdata<=(dack_type==2'b01) ? card_dma : 8'hff;
 end
 wire signed [15:0] voice_left,voice_right,fm_left,fm_right;
 sb_pro2_compact_card #(.CLOCK_HZ(48000000),.OPL_COMPACT(COMPACT)) card_slot(.clk(clk),.reset_n(!reset),
  .program_write(program_write),.program_addr(program_address),.program_data(program_data),.program_valid(program_valid),
  .io_base(16'h0220),.io_addr(io_port),.io_read(strobe&&!io_write),.io_write(strobe&&io_write),.io_wdata(io_wdata[7:0]),
  .io_selected(selected),.io_rdata(card_data),.dma_req(drq),.irq(irq),.dma_ack(acknowledge),.dma_from_device(dack_type==2'b01),
  .dma_data(dack_wdata),.adc_sample(8'h80),.dma_rdata(card_dma),.midi_rx(1'b1),.midi_tx(),.mailbox_overrun(),
  .stereo(),.dac_left(),.dac_right(),
  .voice_left(voice_left),.voice_right(voice_right),.fm_left(fm_left),.fm_right(fm_right));
 pcs286_sidi_audio_mix #(.SHIFT0(1),.SHIFT1(3),.SHIFT2(4)) mix_left(.clk(clk),.gain(volume),.fm(fm_left),.voice(voice_left),.cd(cd_left),.speaker(speaker),.drives(drives),.audio(audio_left));
 pcs286_sidi_audio_mix #(.SHIFT0(1),.SHIFT1(3),.SHIFT2(4)) mix_right(.clk(clk),.gain(volume),.fm(fm_right),.voice(voice_right),.cd(cd_right),.speaker(speaker),.drives(drives),.audio(audio_right));
endmodule
