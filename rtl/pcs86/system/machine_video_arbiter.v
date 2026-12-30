// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Loader owns memory until CRC validation. Thereafter PVGA has priority;
// its reservation prevents instruction/RAM requests starving scanout.
// A physical operation is never cancelled. Reset invalidates its response
// until it drains, even if clients have already left reset. Refresh belongs
// exclusively to the cold-reset controller below this arbiter.
module machine_video_arbiter(
 input wire clk,cold_reset_n,rom_valid,clients_reset_n,loader_reset_n,
 input wire load_request,load_write,input wire [23:0] load_address,input wire [15:0] load_data,
 output wire load_ready,load_done,load_read_valid,
 input wire cpu_request,cpu_write,input wire [23:0] cpu_address,input wire [15:0] cpu_data,input wire [1:0] cpu_mask,
 output wire cpu_ready,cpu_done,cpu_read_valid,
 input wire video_request,video_write,video_reserved,input wire [23:0] video_address,input wire [15:0] video_data,input wire [1:0] video_mask,
 output wire video_ready,video_done,video_read_valid,
 output wire request,write,output wire [23:0] address,output wire [15:0] write_data,output wire [1:0] byte_mask,
 input wire ready,done,read_valid
);
 localparam LOAD=0,CPU=1,VIDEO=2;
 reg busy=0,live=0;reg [1:0] owner=LOAD;
 wire available=cold_reset_n && (!busy || done) && ready;
 wire run=rom_valid && clients_reset_n;
 wire choose_video=run && (video_request || video_reserved);
 assign load_ready=available && !rom_valid && loader_reset_n;
 assign video_ready=available && run;
 assign cpu_ready=available && run && !choose_video;
 assign request=(load_request && load_ready) || (video_request && video_ready) || (cpu_request && cpu_ready);
 assign write=rom_valid?(choose_video?video_write:cpu_write):load_write;
 assign address=rom_valid?(choose_video?video_address:cpu_address):load_address;
 assign write_data=rom_valid?(choose_video?video_data:cpu_data):load_data;
 assign byte_mask=rom_valid?(choose_video?video_mask:cpu_mask):2'b00;
 wire owner_live=live && (owner==LOAD?loader_reset_n:run);
 assign load_done=busy && owner_live && owner==LOAD && done;
 assign cpu_done=busy && owner_live && owner==CPU && done;
 assign video_done=busy && owner_live && owner==VIDEO && done;
 assign load_read_valid=busy && owner_live && owner==LOAD && read_valid;
 assign cpu_read_valid=busy && owner_live && owner==CPU && read_valid;
 assign video_read_valid=busy && owner_live && owner==VIDEO && read_valid;
 always @(posedge clk)begin
  if(!cold_reset_n)begin busy<=0;live<=0;owner<=LOAD;end
  else begin
   if(!owner_live)live<=0;
   if(busy && done)busy<=0;
   if(request && ready)begin busy<=1;live<=1;owner<=rom_valid?(choose_video?VIDEO:CPU):LOAD;end
  end
 end
endmodule
