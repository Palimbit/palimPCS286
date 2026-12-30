// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). MiSTer memory domain.
//
// The SDRAM engine, arbiter and loader run in mem_clk, a multiple of the CPU
// clock from the same PLL. The CPU byte port is already in mem_clk
// (pcs286_mister_ram_front, which keeps the reused lines).
//
// Video memory is not in the SDRAM: it is block memory in the service clock
// (pcs286_mister_vram), next to the VGA that reads and writes it. With it
// in the SDRAM every VGA access crossed to mem_clk and back and waited for
// the SDRAM (320 of the 625 ns of a byte, full-machine simulation), and the
// scan-out competed with the CPU for the memory. The SDRAM's own VRAM ports
// are tied off.
//
// Still crossing here: status flags (two-stage synchronizers), the refresh
// witness (a toggle counted in the service domain) and the words of the BIOS
// file (a queue in pcs286_mister_rom_loader).
`timescale 1ns/1ps
module pcs286_mister_memory #(parameter integer BOOT_WORDS=1,LINEAR_ROM=0,MEMORY_MHZ=96)(
 input wire clk,mem_clk,reset_n,physical_reset_n,
 input wire bios_write,input wire [15:0] bios_word,bios_data,output wire bios_wait,
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output wire rsp_valid,rsp_error,output wire [7:0] rsp_data,output wire [127:0] rsp_line,
 input wire backend_valid,backend_write,input wire [15:0] backend_addr,input wire [31:0] backend_wdata,input wire [3:0] backend_mask,
 output wire backend_ready,backend_rsp,backend_error,output wire [31:0] backend_rdata,
 input wire video_valid,video_reserved,input wire [15:0] video_addr,output wire video_ready,video_rsp,output wire [127:0] video_data,
 output wire bridge_idle,initialized,boot_done,boot_failed,output reg [31:0] refresh_count=0,
 output wire [12:0] dram_addr,output wire [1:0] dram_ba,dram_dqm,
 output wire dram_cke,dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n,inout wire [15:0] dram_dq);
 // Logical reset enters the memory clock through a local release chain.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] memory_start=0;
 always @(posedge mem_clk or negedge reset_n)
  if(!reset_n)memory_start<=0;else memory_start<={memory_start[1:0],1'b1};
 wire memory_reset_n=memory_start[2];
 wire core_idle,core_initialized,core_boot_done,core_boot_failed;
 wire vram_idle;
 pcs286_mister_vram vram(.clk(clk),.reset_n(reset_n),.idle(vram_idle),
  .cpu_valid(backend_valid),.cpu_write(backend_write),.cpu_addr(backend_addr),.cpu_wdata(backend_wdata),.cpu_wmask(backend_mask),
  .cpu_ready(backend_ready),.cpu_rsp_valid(backend_rsp),.cpu_rsp_rdata(backend_rdata),
  .video_valid(video_valid),.video_addr(video_addr),.video_ready(video_ready),.video_rsp_valid(video_rsp),.video_rsp_rdata(video_data));
 assign backend_error=1'b0;
 // Service-side status.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] idle_sync=0,initialized_sync=0,done_sync=0,failed_sync=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] refresh_sync=0;
 reg refresh_toggle=0;
 always @(posedge mem_clk)if({dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n}==4'b0001)refresh_toggle<=!refresh_toggle;
 always @(posedge clk)begin
  idle_sync<={idle_sync[0],core_idle};initialized_sync<={initialized_sync[0],core_initialized};
  done_sync<={done_sync[0],core_boot_done};failed_sync<={failed_sync[0],core_boot_failed};
  refresh_sync<={refresh_sync[1:0],refresh_toggle};
  if(!reset_n)refresh_count<=0;else if(refresh_sync[2]!=refresh_sync[1])refresh_count<=refresh_count+1'b1;
 end
 assign bridge_idle=vram_idle;
 assign initialized=initialized_sync[1];assign boot_done=done_sync[1];assign boot_failed=failed_sync[1];
 pcs286_mister_video_sdram #(.BOOT_WORDS(BOOT_WORDS),.LINEAR_ROM(LINEAR_ROM),.MEMORY_MHZ(MEMORY_MHZ)) core(
  .clk(mem_clk),.reset_n(memory_reset_n),.physical_reset_n(physical_reset_n),
  .bios_clk(clk),.bios_write(bios_write),.bios_word(bios_word),.bios_data(bios_data),.bios_wait(bios_wait),
  .req_valid(req_valid),.req_ready(req_ready),.req_write(req_write),.req_target(req_target),.req_offset(req_offset),.req_data(req_data),
  .rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_data(rsp_data),.rsp_line(rsp_line),
  .backend_valid(1'b0),.backend_write(1'b0),.backend_addr(16'b0),.backend_wdata(32'b0),.backend_mask(4'b0),
  .backend_ready(),.backend_rsp(),.backend_error(),.backend_rdata(),
  .video_valid(1'b0),.video_reserved(1'b0),.video_addr(16'b0),.video_ready(),.video_rsp(),.video_data(),
  .bridge_idle(core_idle),.initialized(core_initialized),.boot_done(core_boot_done),.boot_failed(core_boot_failed),.refresh_count(),
  .dram_addr(dram_addr),.dram_ba(dram_ba),.dram_dqm(dram_dqm),.dram_cke(dram_cke),.dram_cs_n(dram_cs_n),
  .dram_ras_n(dram_ras_n),.dram_cas_n(dram_cas_n),.dram_we_n(dram_we_n),.dram_dq(dram_dq));
endmodule
