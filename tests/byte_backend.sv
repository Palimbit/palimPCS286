// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Authored simulation fixture, not SDRAM RTL.
`timescale 1ns/1ps
module byte_backend #(parameter RAM_MIB=2)(
 input wire clk,reset,input wire backend_valid,output wire backend_ready,
 input wire [1:0] backend_target,input wire [23:0] backend_offset,
 input wire backend_write,input wire [7:0] backend_wdata,
 output reg backend_rsp_valid=0,input wire backend_rsp_ready,
 output reg backend_error=0,output reg [7:0] backend_rdata=0,
 input wire [7:0] latency,input wire stalls,fail_enable,input wire [23:0] fail_offset,
 output integer requests=0,output integer writes=0
);
 reg [7:0] ram[0:RAM_MIB*1048576-1];
 reg [7:0] rom[0:131071];
 reg pending=0,saved_error=0;reg [7:0] saved_data=0;
 integer ticks=0,delay_left=0,i;
 string ram_file,rom_file;
 assign backend_ready=!reset&&!pending&&!backend_rsp_valid&&(!stalls||(ticks%3!=0));
 initial begin
  for(i=0;i<RAM_MIB*1048576;i=i+1)ram[i]=0;
  for(i=0;i<131072;i=i+1)rom[i]=0;
  if($value$plusargs("ram=%s",ram_file))$readmemh(ram_file,ram);
  if($value$plusargs("rom=%s",rom_file))$readmemh(rom_file,rom);
 end
 always @(posedge clk)begin
  if(reset)begin pending<=0;backend_rsp_valid<=0;backend_error<=0;
   backend_rdata<=0;ticks<=0;delay_left<=0;requests<=0;writes<=0;end
  else begin
   ticks<=ticks+1;
   if(backend_rsp_valid&&backend_rsp_ready)backend_rsp_valid<=0;
   if(pending)begin
    if(delay_left==0)begin
     pending<=0;backend_rsp_valid<=1;backend_rdata<=saved_data;backend_error<=saved_error;
    end else delay_left<=delay_left-1;
   end
   if(backend_valid&&backend_ready)begin
    requests<=requests+1;pending<=1;delay_left<=latency;saved_data<=0;
    saved_error<=(fail_enable&&backend_offset==fail_offset)||backend_target>=2||
      (backend_target==0&&backend_offset>=RAM_MIB*1048576)||
      (backend_target==1&&(backend_offset>=131072||backend_write));
    if(!(fail_enable&&backend_offset==fail_offset))begin
     if(backend_target==0&&backend_offset<RAM_MIB*1048576)begin
      if(backend_write)begin ram[backend_offset]<=backend_wdata;writes<=writes+1;end
      else saved_data<=ram[backend_offset];
     end else if(backend_target==1&&backend_offset<131072&&!backend_write)
      saved_data<=rom[backend_offset];
    end
   end
  end
 end
endmodule
