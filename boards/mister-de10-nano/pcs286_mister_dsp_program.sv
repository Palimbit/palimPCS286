// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The DSP program of the sound card from the loader's clock (pcs286_mister_bios)
// to the machine's. A byte and its address are held from one host_write to the
// next, and a toggle through two flip-flops of clk tells when they can be
// taken; the loader leaves at least four of its clocks between two bytes.
// host_valid is a level, low from the start of a load to its end, so it is low
// here long before the first byte of a program and rises after the last one.
`timescale 1ns/1ps
module pcs286_mister_dsp_program(
 input wire host_clk,host_write,input wire [11:0] host_address,input wire [7:0] host_data,input wire host_valid,
 input wire clk,output reg write=0,output reg [11:0] address=0,output reg [7:0] data=0,output wire valid);
 reg toggle=0;reg [19:0] held=0;
 always @(posedge host_clk)if(host_write)begin held<={host_address,host_data};toggle<=!toggle;end
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] toggle_sync=0,valid_sync=0;
 reg seen=0;
 always @(posedge clk)begin
  toggle_sync<={toggle_sync[0],toggle};valid_sync<={valid_sync[0],host_valid};
  seen<=toggle_sync[1];write<=toggle_sync[1]!=seen;
  if(toggle_sync[1]!=seen)begin address<=held[19:8];data<=held[7:0];end
 end
 assign valid=valid_sync[1];
endmodule
