// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See COPYING.
// The PCS 286 video: the Paradise PVGA1A-JK (component palimPVGA1A) with its
// board connections. The chip runs with Input Status 1 from its CRTC
// registers; the monitor sense is the colour-monitor load on the RAMDAC.
// Board parts kept here:
// - a memory cycle the chip does not decode reads FFh from the open ISA bus;
// - the video clock: with MASTER_CLOCK the board's pixel clock gives one dot
//   enable per dot while it is valid, otherwise the chip's own tick;
// - EXTERNAL_SYNC_COMPAT: the analogue-sync phase adapter pcs286_vga_hsync;
// - MISTER_SCANOUT: the scaler takes the display window (also while the
//   screen is blanked) and positive syncs that idle when nothing is shown.
// DIAG_PORT (diagnostic builds only, 0 otherwise): a byte written to 3DEh
// selects a probe register that a read of 3DFh returns instead of the open
// bus. The PVGA1A does not decode 3DEh/3DFh.
`timescale 1ns/1ps
module pcs286_pvga_video #(parameter EXTERNAL_SYNC_COMPAT=0, MISTER_SCANOUT=0, MASTER_CLOCK=0, DIAG_PORT=0, parameter [2:0] MONITOR_LOAD=3'b111)(
 input wire clk,reset_n,bridge_idle,master_dot,master_ready,
 input wire req_valid,req_io,req_write,input wire[19:0]req_addr,input wire[7:0]req_data,
 output wire req_ready,rsp_valid,rsp_error,output wire[7:0]rsp_data,
 output wire backend_valid,backend_write,input wire backend_ready,backend_rsp,backend_error,
 output wire[15:0]backend_addr,output wire[31:0]backend_wdata,output wire[3:0]backend_mask,input wire[31:0]backend_rdata,
 output wire video_valid,video_reserved,output wire[15:0]video_addr,input wire video_ready,video_rsp,input wire[127:0]video_data,
 output wire [11:0] raster_x,output wire [10:0] raster_y,output wire raster_visible,
 output wire configured,fault,hsync,vsync,output wire pixel_ce_out,raster_border,output wire[4:0]red,blue,output wire[5:0]green,
 output wire [1:0] vclk_select,output wire pclk_divided,output wire [79:0] scan_config
);
 wire chip_error,unclaimed,chip_visible,chip_border,chip_hsync,chip_vsync,crt_irq;wire [7:0] chip_data;
 // The 80286 has no bus error input: a memory cycle the chip decodes and does
 // not serve ends as one of the open bus, FFh to a read. Only an error of the
 // video memory is passed on; the chip answers after the memory does.
 reg memory_error=0;
 always @(posedge clk)
  if(!reset_n)memory_error<=0;
  else if(backend_rsp && backend_error)memory_error<=1;
  else if(req_valid && req_ready)memory_error<=0;
 assign rsp_error=chip_error && memory_error;
 palim_pvga1a_video #(.MONITOR_LOAD(MONITOR_LOAD),.EXTERNAL_DOT_ENABLE(MASTER_CLOCK),.STATUS_FROM_REGISTERS(1)) chip(
  .clk(clk),.reset_n(reset_n),.bridge_idle(bridge_idle),.dot_ce(master_ready && master_dot),.monitor_detect(1'b0),
  .req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(chip_error),.rsp_data(chip_data),.rsp_unclaimed(unclaimed),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),.backend_rsp(backend_rsp),
  .backend_error(backend_error),.backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),
  .backend_rdata(backend_rdata),.video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
  .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),.raster_x(raster_x),.raster_y(raster_y),
  .raster_visible(chip_visible),.configured(configured),.fault(fault),.hsync(chip_hsync),.vsync(chip_vsync),
  .pixel_ce_out(pixel_ce_out),.raster_border(chip_border),.red(red),.blue(blue),.green(green),
  .vclk_select(vclk_select),.pclk_divided(pclk_divided),.crt_irq(crt_irq),.scan_config(scan_config),.ds16_n(),.sfdbk_n());
 // The chip leaves the data bus floating on an undecoded memory cycle.
 wire [7:0] bus_data=unclaimed?8'hff:chip_data;
 generate if(DIAG_PORT)begin:diag
  // Probe registers, all in this clock: 0 A5h; 1-4 reserved, read 00h;
  // 5 latched Miscellaneous Output; 6 {graphics engine, 0, latched Clocking
  // Mode}; 7 {dot enable seen, master ready, vclk_select, pclk_divided, hsync,
  // vsync, fault}; 8 frames shown (vsync rises); 9 scan-out fetches [15:8];
  // 10 VRAM host writes [15:8]; 11 dots [23:16].
  reg [3:0] index=0;reg probe_read=0,dot_seen=0;reg [7:0] frames=0,value;reg vsync_q=0;
  reg [15:0] fetches=0,writes=0;reg [23:0] dots=0;
  wire accept=req_valid && req_ready && req_io;
  always @(posedge clk)begin
   if(!reset_n)begin index<=0;probe_read<=0;frames<=0;fetches<=0;writes<=0;dots<=0;dot_seen<=0;vsync_q<=0;end
   else begin
    if(accept && req_write && req_addr==20'h3de)index<=req_data[3:0];
    if(accept)probe_read<=!req_write && req_addr==20'h3df;
    vsync_q<=vsync;if(vsync && !vsync_q)frames<=frames+1'b1;
    if(video_valid && video_ready)fetches<=fetches+1'b1;
    if(backend_valid && backend_ready && backend_write)writes<=writes+1'b1;
    if(pixel_ce_out)begin dots<=dots+1'b1;dot_seen<=1'b1;end
    if(rsp_valid && probe_read && index==7 && !pixel_ce_out)dot_seen<=1'b0;
   end
  end
  always @*begin
   case(index)
    0:value=8'ha5;1,2,3,4:value=8'h00;
    5:value=scan_config[55:48];6:value={scan_config[70],1'b0,scan_config[69:64]};
    7:value={dot_seen,master_ready,vclk_select,pclk_divided,hsync,vsync,fault};
    8:value=frames;9:value=fetches[15:8];10:value=writes[15:8];11:value=dots[23:16];
    default:value=bus_data;
   endcase
  end
  assign rsp_data=probe_read && index<12 ? value : bus_data;
 end else begin:no_diag
  assign rsp_data=bus_data;
 end endgenerate
 // The PVGA1A interrupt pin is not connected on this board (IBM AT practice,
 // datasheet 19-9); no board document says otherwise.
 wire unused_crt_irq=crt_irq;
 assign raster_visible=MISTER_SCANOUT?scan_config[71]:chip_visible;
 assign raster_border=MISTER_SCANOUT?(scan_config[72] && scan_config[71]):chip_border;
 wire raw_hsync;
 generate if(EXTERNAL_SYNC_COMPAT)begin:external_sync
  pcs286_vga_hsync #(.CENTER_80(MISTER_SCANOUT)) external_hs(.clk(clk),.reset_n(reset_n),
   .enabled(configured && !scan_config[70]),.crtc({152'b0,scan_config[47:0]}),.misc(scan_config[55:48]),.pr2(scan_config[63:56]),
   .seq_clocking(scan_config[69:64]),.x(raster_x),.native_hsync(chip_hsync),.hsync(raw_hsync),.adjusted());
 end else begin:native_sync
  assign raw_hsync=chip_hsync;
 end endgenerate
 wire connector_hsync;
 generate if(EXTERNAL_SYNC_COMPAT && MISTER_SCANOUT)begin:graphics_sync
  pcs286_hsync_advance #(.ADVANCE(16)) advance(.clk(clk),.reset_n(reset_n),.enabled(configured && scan_config[70]),
   .pixel_ce(pixel_ce_out),.negative(scan_config[54]),.native_hsync(raw_hsync),.hsync(connector_hsync),.locked());
 end else begin:programmed_sync
  assign connector_hsync=raw_hsync;
 end endgenerate
 // Both sources at the MiSTer video mux idle at HS=1, VS=0; sys_top sets the
 // connector polarity.
 assign hsync=MISTER_SCANOUT ? (!configured || (connector_hsync ^ !scan_config[54])) : raw_hsync;
 assign vsync=MISTER_SCANOUT ? (configured && (chip_vsync ^ scan_config[55])) : chip_vsync;
endmodule
