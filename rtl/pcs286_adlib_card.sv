// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// AdLib Music Synthesizer Card: a YM3812 at 388h (address, status) and 389h
// (data) of the I/O channel, clocked by OSC/4 (3.579545 MHz). The card has no
// interrupt line and nothing reads back at 389h. The YM3812 is JTOPL2 (Jose
// Tejada); cen is its enable, one clk cycle per cycle of OSC/4, and COMPACT
// is its parameter (memories instead of shift registers, same outputs).
`timescale 1ns/1ps
module pcs286_adlib_card #(parameter COMPACT=2)(
 input wire clk,reset,cen,
 // address: port bit 0. A request is taken when valid and ready; its reply
 // waits for rsp_ready.
 input wire req_valid,req_write,req_address,input wire [7:0] req_wdata,output wire req_ready,
 output reg rsp_valid,input wire rsp_ready,output reg [7:0] rsp_rdata,
 output wire signed [15:0] pcm,output wire sample);
 // The chip is held in reset for 128 enables, more than one turn of its
 // eighteen operator slots.
 reg [7:0] reset_count=8'd128;wire chip_reset=reset_count!=0;
 reg pending=0,address=0;reg [7:0] data=0;
 wire [7:0] status;
 wire issue=pending&&cen&&!chip_reset;
 assign req_ready=!reset&&!chip_reset&&!pending&&!rsp_valid;
 jtopl2 #(.COMPACT(COMPACT)) ym3812(.rst(chip_reset),.clk(clk),.cen(cen),.din(data),.addr(address),.cs_n(!issue),.wr_n(!issue),
  .dout(status),.irq_n(),.snd(pcm),.sample(sample));
 always @(posedge clk)begin
  if(reset)begin reset_count<=8'd128;pending<=0;rsp_valid<=0;end
  else begin
   if(cen&&chip_reset)reset_count<=reset_count-1'b1;
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   if(req_valid&&req_ready)begin
    address<=req_address;data<=req_wdata;
    if(req_write)pending<=1;
    else begin rsp_valid<=1;rsp_rdata<=req_address?8'hff:status;end
   end
   // The write strobe lasts one enable of the chip; then the reply.
   if(issue)begin pending<=0;rsp_valid<=1;rsp_rdata<=8'hff;end
  end
 end
endmodule
