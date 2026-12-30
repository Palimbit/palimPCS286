// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The PVGA1A of the PCS 286 on the SiDi: the chip with its colour-monitor
// load, clocked by its own dot clock (one dot per clk cycle). A memory cycle
// the chip does not decode reads FFh from the open bus. The syncs go to the
// connector with the polarity the chip gives them.
`timescale 1ns/1ps
module pcs286_sidi_video #(parameter integer SHARED_RASTER=1,WINDOW_RAM_DELAY=1,SPLIT_ROW_CACHE=1,COMPACT_DISPLAY=1,COMPACT_HOST=1)(
 input wire clk,reset_n,bridge_idle,
 input wire req_valid,req_io,req_write,input wire [19:0] req_addr,input wire [7:0] req_data,
 output wire req_ready,rsp_valid,rsp_error,output wire [7:0] rsp_data,
 output wire backend_valid,backend_write,input wire backend_ready,backend_rsp,backend_error,
 output wire [15:0] backend_addr,output wire [31:0] backend_wdata,output wire [3:0] backend_mask,input wire [31:0] backend_rdata,
 output wire video_valid,video_reserved,output wire [15:0] video_addr,input wire video_ready,video_rsp,input wire [127:0] video_data,
 output wire [11:0] raster_x,output wire [10:0] raster_y,output wire visible,border,fault,hsync,vsync,pixel_ce,
 output wire [4:0] red,blue,output wire [5:0] green,output wire [1:0] vclk_select);
 wire chip_error,unclaimed;wire [7:0] chip_data;
 // The 80286 has no bus error input: a memory cycle the chip decodes and does
 // not serve ends as one of the open bus, FFh to a read. Only an error of the
 // video memory is passed on; the chip answers after the memory does.
 reg memory_error=0;
 always @(posedge clk)
  if(!reset_n)memory_error<=0;
  else if(backend_rsp && backend_error)memory_error<=1;
  else if(req_valid && req_ready)memory_error<=0;
 assign rsp_error=chip_error && memory_error;
 palim_pvga1a_video #(.MONITOR_LOAD(3'b111),.EXTERNAL_DOT_ENABLE(1),.STATUS_FROM_REGISTERS(1),.FREE_RUNNING_SYNC(1),
  .SHARED_RASTER(SHARED_RASTER),.WINDOW_RAM_DELAY(WINDOW_RAM_DELAY),.SPLIT_ROW_CACHE(SPLIT_ROW_CACHE),.COMPACT_DISPLAY(COMPACT_DISPLAY),.COMPACT_HOST(COMPACT_HOST),
  .ROW_CACHE_RAM_STYLE("M9K, no_rw_check"),.WINDOW_RAM_STYLE("M9K")) chip(
  .clk(clk),.reset_n(reset_n),.bridge_idle(bridge_idle),.dot_ce(1'b1),.monitor_detect(1'b0),
  .req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_data),
  .req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(chip_error),.rsp_data(chip_data),.rsp_unclaimed(unclaimed),
  .backend_valid(backend_valid),.backend_write(backend_write),.backend_ready(backend_ready),.backend_rsp(backend_rsp),
  .backend_error(backend_error),.backend_addr(backend_addr),.backend_wdata(backend_wdata),.backend_mask(backend_mask),
  .backend_rdata(backend_rdata),.video_valid(video_valid),.video_reserved(video_reserved),.video_addr(video_addr),
  .video_ready(video_ready),.video_rsp(video_rsp),.video_data(video_data),.raster_x(raster_x),.raster_y(raster_y),
  .raster_visible(visible),.configured(),.fault(fault),.hsync(hsync),.vsync(vsync),
  .pixel_ce_out(pixel_ce),.raster_border(border),.red(red),.blue(blue),.green(green),
  .vclk_select(vclk_select),.pclk_divided(),.crt_irq(),.scan_config());
 assign rsp_data=unclaimed?8'hff:chip_data;
endmodule
