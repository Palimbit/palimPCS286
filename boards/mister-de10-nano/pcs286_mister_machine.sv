// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Native PCS286 board consumer.
// The generated body retains the owned EP55 composition's notices. Only
// platform clocks, input, media and pin wiring change; no CPU/POST shortcuts.
`timescale 1ns/1ps
`include "pcs286_video_boot.vh"
module pcs286_mister_machine #(parameter integer MODE=3,PRIVATE_BIOS=0,CMOS_MOUNT_WAIT=1<<22,AUDIO_ENABLE=0,COMPACT_CPU=0,REGULAR_VIDEO=0,
 // Diagnostic builds only, 0 in every product build (docs/diagnostics.md):
 // DIAG_RESET, the CPU reset recorder at 2E0h-2EFh; DIAG_VIDEO, the video
 // probe at 3DEh/3DFh.
 DIAG_RESET=0,DIAG_VIDEO=0,
 // An 80287 in the coprocessor socket (pcs286_system NPX_PRESENT); 0 by
 // default, 1 in the build with PCS286_NPX (pcs286_options.vh).
 NPX_PRESENT=0,
 // The CD-ROM card (pcs286_mister_cdrom: 170h-177h, 376h, IRQ15); 0 by
 // default, 1 in the build with PCS286_CDROM (pcs286_options.vh).
 CDROM_ENABLE=0,parameter real SIM_PIXEL_PPM=0.0)(
 input wire clk,mem_clk,video_clk,cpu_locked,video_locked,host_reset_n,
 input wire sound_clk,
 // Menu: {drive sound: 0 Normal, 1 Low, 2 High, 3 off; speaker off; volume:
 // 0 High, 1 Max, 2 Normal}, taken at once; memory, sound card
 // (0 Sound Blaster, 1 AdLib, 2 none), its IRQ (0: 5, 1: 7) and expanded
 // memory, taken while the machine is in reset.
 input wire [4:0] audio_settings,input wire [2:0] ram_setting,input wire [1:0] sound_card,input wire sound_irq7,ems_enable,input wire floppy_write_enable,
 // The DSP program of the sound card in video_clk (pcs286_mister_bios).
 input wire dsp_write,input wire [11:0] dsp_address,input wire [7:0] dsp_data,input wire dsp_valid,
 output wire signed [15:0] audio_left,audio_right,
 input wire bios_write,input wire [15:0] bios_word,bios_data,output wire bios_wait,
 input wire key_valid,input wire [7:0] key_data,output wire key_ready,
 // Host mouse movement in the CPU clock (pcs286_mister_mouse).
 input wire mouse_event,input wire [2:0] mouse_buttons,input wire [8:0] mouse_dx,mouse_dy,
 // The MiSTer's date and time in the CPU clock (pcs286_mister_host_time).
 input wire host_time_valid,input wire [55:0] host_time,output wire host_time_busy,
 // Serial connector of the VL16C451: {SIN, CTS~, DSR~, CD~, RI~} in, {SOUT,
 // RTS~, DTR~} out, line levels; asynchronous inputs.
 input wire [4:0] serial_in,output wire [2:0] serial_out,
 input wire allow_writes,img_readonly,input wire [2:0] img_mounted,
 input wire [63:0] img_size,output wire [2:0] sd_rd,sd_wr,
 output wire [31:0] sd_lba,output wire [7:0] sd_buff_din,
 input wire [2:0] sd_ack,input wire sd_buff_wr,
 input wire [13:0] sd_buff_addr,input wire [7:0] sd_buff_dout,
 // CD-ROM card with CDROM_ENABLE: cd_enable, the menu's choice, is taken
 // while the machine is in reset. Two image slots {CD image, CD-ROM}, whose
 // data are sd_buff_dout with cd_buff_wr.
 input wire cd_enable,input wire [1:0] cd_img_mounted,cd_sd_ack,input wire cd_buff_wr,
 output wire [1:0] cd_sd_rd,output wire [31:0] cd_sd_lba,output wire [5:0] cd_sd_blk_cnt,
 output wire led_n,output reg hsync=1,vsync=1,
 output reg [4:0] red=0,blue=0,output reg [5:0] green=0,
 output reg video_de=0,pixel_enable=0,output wire machine_failed,machine_ready,display_ready,
 output wire [319:0] trace_video,output wire [7:0] trace_clock,
 output wire [31:0] trace_refresh,trace_signals,
 output wire [3:0] trace_events,
 output wire [36:0] trace_ports,
 output wire [95:0] trace_fault_info,
 output wire present_clk,present_reset_n,present_clock25,present_ready,present_fault,
 output wire present_ce,present_hs,present_vs,present_de,output wire [15:0] present_rgb,
 // Diagnostic video probe (DIAG_VIDEO): the startup selector's choice and its
 // accepted-frame pulse, both already in video_clk.
 input wire diag_selected,diag_frame,
 output wire [31:0] trace_dram,output reg [31:0] trace_video_address=0,output wire [31:0] trace_cpu_address,
 output wire dram_cke,dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n,
 output wire [12:0] dram_addr,output wire [1:0] dram_ba,dram_dqm,
 inout wire [15:0] dram_dq
);
 // CPU-domain menu reset is only an asynchronous assertion into VIDEO.
 // Its synchronous release also distinguishes intentional restart from the
 // existing PLL-loss diagnostic without a CPU->VIDEO synchronous data path.
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] host_video_reset_sync=0;
 always @(posedge video_clk or negedge host_reset_n)
  if(!host_reset_n)host_video_reset_sync<=0;else host_video_reset_sync<={host_video_reset_sync[0],1'b1};
 wire master_dot,master_ready;wire [7:0] clock_probe;
 // Passive, non-atomic telemetry during mode transitions. Interpret stable
 // before/after snapshots; operational control remains inside its own CDC.
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [7:0] clock_probe_sync1=0,clock_probe_sync2=0;
 always @(posedge video_clk)begin clock_probe_sync1<=clock_probe;clock_probe_sync2<=clock_probe_sync1;end
 assign trace_clock=clock_probe_sync2;
`define PCS286_HDD
`include "pcs286_mister_body.vh"
`undef PCS286_HDD
 generate if(REGULAR_VIDEO)begin:regular
  pcs286_mister_video_domain #(.SIM_PPM(SIM_PIXEL_PPM)) domain(.ref_clk(sound_clk),.service_clk(video_clk),
   .reset_n(cpu_locked&&video_locked),.clock_select(video_clock_select),.divided(video_clock_divided),
   .raster_ready(video_reset_n&&configured&&!failed),.source_ce(pixel_enable),.source_hs(hsync),.source_vs(vsync),
   .source_de(video_de),.source_rgb({red,green,blue}),.master_dot(master_dot),.master_ready(master_ready),
   .pixel_clk(present_clk),.pixel_reset_n(present_reset_n),.clock_25(present_clock25),.pixel_ce(present_ce),
   .hs(present_hs),.vs(present_vs),.de(present_de),.rgb(present_rgb),.output_ready(present_ready),
   .output_fault(),.output_epoch_n(),.source_epoch_n(),.service_fault(present_fault),.clock_debug(clock_probe));
 end else begin:legacy_video
  assign master_dot=0;assign master_ready=1;assign clock_probe=0;
  assign present_clk=video_clk;assign present_reset_n=cpu_locked&&video_locked;assign present_clock25=0;
  assign present_ce=pixel_enable;assign present_hs=hsync;assign present_vs=vsync;assign present_de=video_de;
  assign present_rgb={red,green,blue};assign present_ready=display_ready;assign present_fault=0;
 end endgenerate
 pcs286_mister_io_fault fault_probe(.cpu_clk(clk),.video_clk(video_clk),
  .cpu_reset(!cpu_start[2]),.video_reset(!cold_reset_n),.cpu_failed(cpu_failed),
  .protected_mode(diagnostic[4]),.cpu_state(cpu_debug),.bus_state(bus_debug),
  .fault_opcode(diagnostic[12:5]),.fault_info(trace_fault_info));
 always @(posedge video_clk)begin
  video_de<=cold_reset_n&&!failed&&raster_visible&&!raster_border;
  pixel_enable<=cold_reset_n&&pixel_ce_out;
 end
 assign machine_failed=failed||sd_quarantined;
 assign machine_ready=!reset;
 assign display_ready=video_reset_n&&!failed;
 assign trace_video=video_debug;
 assign trace_refresh=refresh_count;
 assign trace_signals={8'b0,sd_quarantined,cold_reset_n,failed,boot_failed,boot_done,video_reset_n,configured,fault,
  bridge_idle,vga_dst_up,memory_probe2[68],video_valid,video_reserved,video_ready,video_rsp,memory_probe2[67],memory_probe2[66],memory_reply,memory_probe2[65],
  vmem_valid,vmem_ready,vmem_rsp,vmem_error,memory_probe2[64]};
 assign trace_events={memory_reply,memory_accept,video_rsp,video_valid&&video_ready};
 assign trace_ports={video_reset_n,req_valid&&req_ready&&req_io,req_write,rsp_valid,rsp_error,
  req_addr[15:0],req_data,rsp_data};
 always @(posedge video_clk)if(trace_events[0])trace_video_address<={16'b0,video_addr};
 // The CPU byte port and the SDRAM pads live in mem_clk. The trace keeps its
 // service-clock format: last pad command and last CPU address are held in
 // mem_clk, accepted/replied operations become toggles, and the whole probe
 // is re-registered twice. As with the clock probe it is passive and
 // non-atomic while changing; pad addresses now include the XS-DS mask rule.
 reg [31:0] dram_hold=0,cpu_address_hold=0;reg accept_toggle=0,reply_toggle=0;
 always @(posedge mem_clk)begin
  if(!dram_cs_n&&{dram_ras_n,dram_cas_n,dram_we_n}!=3'b111)
   dram_hold<={11'b0,dram_cke,dram_ras_n,dram_cas_n,dram_we_n,dram_dqm,dram_ba,dram_addr};
  if(mr&&mready)begin cpu_address_hold<={5'b0,mt,mw,ma};accept_toggle<=!accept_toggle;end
  if(mrsp)reply_toggle<=!reply_toggle;
 end
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [70:0] memory_probe1=0,memory_probe2=0;
 reg [1:0] memory_event_seen=0;
 always @(posedge video_clk)begin
  memory_probe1<={accept_toggle,reply_toggle,ram_dst_up,mr,mready,merror,mw,dram_hold,cpu_address_hold};
  memory_probe2<=memory_probe1;memory_event_seen<=memory_probe2[70:69];
 end
 wire memory_accept=memory_probe2[70]!=memory_event_seen[1],memory_reply=memory_probe2[69]!=memory_event_seen[0];
 assign trace_dram=memory_probe2[63:32];assign trace_cpu_address=memory_probe2[31:0];
endmodule
