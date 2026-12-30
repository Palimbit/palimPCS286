// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Reuse the qualified EP55 video path.
`timescale 1ns/1ps
module pcs286_mister_video_sdram #(parameter integer BOOT_WORDS=1,LINEAR_ROM=0,MEMORY_MHZ=96)(input wire clk,reset_n,physical_reset_n,
 input wire bios_clk,bios_write,input wire [15:0] bios_word,bios_data,output wire bios_wait,
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output wire rsp_valid,rsp_error,output wire [7:0] rsp_data,output wire [127:0] rsp_line,
 input wire backend_valid,backend_write,input wire [15:0] backend_addr,input wire [31:0] backend_wdata,input wire [3:0] backend_mask,
 output wire backend_ready,backend_rsp,backend_error,output wire [31:0] backend_rdata,
 input wire video_valid,video_reserved,input wire [15:0] video_addr,output wire video_ready,video_rsp,output wire [127:0] video_data,
 output wire bridge_idle,initialized,boot_done,boot_failed,output reg [31:0] refresh_count=0,
 output wire [12:0] dram_addr,output wire [1:0] dram_ba,dram_dqm,
 output wire dram_cke,dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n,inout wire [15:0] dram_dq);
 // PLL loss is the only cold reset. Release in the SDRAM clock domain.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] physical_start=0;
 always @(posedge clk or negedge physical_reset_n)
  if(!physical_reset_n)physical_start<=0;else physical_start<={physical_start[1:0],1'b1};
 wire client_reset_n=reset_n&&boot_done;
 wire lr,lw,lready,ldone,lread;wire [23:0] la;wire [15:0] ld;wire [1:0] lm;
 wire cr,cw,cready,cdone,cread;wire [23:0] ca;wire [15:0] cd;wire [1:0] cm;
 wire vr,vw,vready,vdone,vread,arbiter_video_ready;wire [23:0] va;wire [15:0] vd;wire [1:0] vm;
 wire request,write,ready,done,read_valid;wire [23:0] address;wire [15:0] write_data,read_data;wire [1:0] byte_mask;wire [2:0] read_index;
 // The BIOS of the user (LINEAR_ROM), or the short program of the simulations.
 generate if(LINEAR_ROM!=0)begin:rom
  pcs286_mister_rom_loader loader(.clk(clk),.physical_reset_n(physical_reset_n),.memory_up(physical_start[2]),.reset_n(reset_n),.initialized(initialized),
   .host_clk(bios_clk),.host_write(bios_write),.host_word(bios_word),.host_data(bios_data),.host_wait(bios_wait),
   .request(lr),.write(lw),.address(la),.write_data(ld),.byte_mask(lm),.ready(lready),.done(ldone),.read_valid(lread),
   .read_index(read_index),.read_data(read_data),.complete(boot_done),.failed(boot_failed));
 end else begin:program_rom
  assign bios_wait=0;
  pcs286_mister_video_boot #(.COUNT(BOOT_WORDS)) loader(.request(lr),.write(lw),.address(la),.write_data(ld),.byte_mask(lm),
   .ready(lready),.done(ldone),.read_valid(lread),.complete(boot_done),.failed(boot_failed),.*);
 end endgenerate
 pcs286_mister_burst_line bytes(.reset_n(client_reset_n),.request(cr),.write(cw),.address(ca),.write_data(cd),.byte_mask(cm),
  .ready(cready),.done(cdone),.read_valid(cread),.*);
 // Original EP55 fullrate bridge, with storage moved beyond the2MiB RAM.
 pvga1a_fullrate_bridge #(.BASE_WORD(24'h200000)) vram(.reset_n(client_reset_n),.cpu_valid(backend_valid),.cpu_write(backend_write),
  .cpu_addr(backend_addr),.cpu_wdata(backend_wdata),.cpu_wmask(backend_mask),.cpu_ready(backend_ready),.cpu_rsp_valid(backend_rsp),
  .cpu_rsp_error(backend_error),.cpu_rsp_rdata(backend_rdata),.video_rsp_valid(video_rsp),.video_rsp_rdata(video_data),
  .video_word_valid(),.video_word_index(),.video_word_data(),.request(vr),.write(vw),.word_address(va),.write_data(vd),.byte_mask(vm),
  .ready(vready),.done(vdone),.read_valid(vread),.*);
 // Board scheduling policy, not original chip timing. A full text-row
 // reservation can cover the guest's entire vertical-retrace window. Give
 // instruction/data fetches bounded service without cancelling a burst.
 localparam integer CPU_VIDEO_QUOTA=1;
 reg [7:0] video_budget_used=0;
 wire cpu_turn=CPU_VIDEO_QUOTA!=0 && cr && video_budget_used>=CPU_VIDEO_QUOTA;
 always @(posedge clk)begin
  if(!client_reset_n)video_budget_used<=0;
  else if(cr&&cready)video_budget_used<=0;
  else if(vr&&vready&&video_budget_used<CPU_VIDEO_QUOTA)
   video_budget_used<=video_budget_used+1'b1;
 end
 assign vready=arbiter_video_ready&&!cpu_turn;
 machine_video_arbiter arbiter(.cold_reset_n(physical_start[2]),.rom_valid(boot_done),.clients_reset_n(client_reset_n),.loader_reset_n(LINEAR_ROM!=0||reset_n),
  .load_request(lr),.load_write(lw),.load_address(la),.load_data(ld),.load_ready(lready),.load_done(ldone),.load_read_valid(lread),
  .cpu_request(cr),.cpu_write(cw),.cpu_address(ca),.cpu_data(cd),.cpu_mask(cm),.cpu_ready(cready),.cpu_done(cdone),.cpu_read_valid(cread),
  .video_request(vr&&!cpu_turn),.video_write(vw),.video_reserved(!cpu_turn&&(video_reserved||backend_valid||vr||!bridge_idle)),.video_address(va),.video_data(vd),.video_mask(vm),
  .video_ready(arbiter_video_ready),.video_done(vdone),.video_read_valid(vread),.*);
 // CL2/BL8 protocol of the EP55 profile at the MiSTer memory clock. Logical resets
 // never reset this controller or interrupt refresh.
 pcs286_mister_sdram96 #(.CLOCK_MHZ(MEMORY_MHZ)) memory(.reset_n(physical_start[2]),.word_address(address),.*);
 always @(posedge clk)if(!reset_n)refresh_count<=0;else if({dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n}==4'b0001)refresh_count<=refresh_count+1'b1;
endmodule
