// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Serialized ATA/RTC/VGA IO owner.
`timescale 1ns/1ps
module pcs286_ata_io #(parameter integer CMOS_ENABLE=0,CMOS_QUIET_CYCLES=24000000,GUEST_SAFE=0)(
 input wire clk,reset,rtc_tick,
 input wire io_valid,io_write,io_word,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,
 output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire video_valid,video_write,video_word,output wire [15:0] video_port,video_wdata,
 input wire video_ready,video_rsp_valid,output wire video_rsp_ready,
 input wire [15:0] video_rdata,input wire [1:0] video_error,
 input wire uio_start,uio_stop,uio_abort,uio_valid,input wire [7:0] uio_rx,output wire [7:0] cmos_tx,
 output wire cmos_boot_done,cmos_irq8,cmos_nmi_mask,cmos_calendar_error,cmos_save_error,
 output wire irq14,input wire media_present,model_40,media_writable,
 output wire block_valid,input wire block_ready,output wire block_write,output wire [31:0] block_lba,
 input wire [7:0] block_read_index,output wire [15:0] block_read_data,
 input wire block_load_valid,input wire [7:0] block_load_index,input wire [15:0] block_load_data,
 input wire block_rsp_valid,output wire block_rsp_ready,input wire block_error
);
 reg active=0;reg [1:0] owner=0;
 wire selected=(io_port>=16'h1f0&&io_port<=16'h1f7)||io_port==16'h3f6;
 wire cmos_selected=CMOS_ENABLE&&(io_port==16'h70||io_port==16'h71);
 wire ata_ready,ata_valid,cmos_ready,cmos_valid;wire [15:0] ata_data,cmos_data;wire [1:0] ata_error,cmos_error;
 assign io_ready=!reset&&!active&&(selected?ata_ready:cmos_selected?cmos_ready:video_ready);
 assign io_rsp_valid=!reset&&active&&(owner==1?ata_valid:owner==2?cmos_valid:video_rsp_valid);
 assign io_rdata=owner==1?ata_data:owner==2?cmos_data:video_rdata;
 assign io_error=owner==1?ata_error:owner==2?cmos_error:video_error;
 assign video_valid=io_valid&&!active&&!selected&&!cmos_selected&&!reset;
 assign video_write=io_write;assign video_word=io_word;assign video_port=io_port;assign video_wdata=io_wdata;
 assign video_rsp_ready=active&&owner==0&&io_rsp_ready&&!reset;
 pcs286_ata_pio controller(.clk(clk),.reset(reset),.req_valid(io_valid&&!active&&selected),.req_ready(ata_ready),
  .req_write(io_write),.req_word(io_word),.req_debug(1'b0),.req_port(io_port),.req_wdata(io_wdata),
  .rsp_valid(ata_valid),.rsp_ready(active&&owner==1&&io_rsp_ready),.rsp_rdata(ata_data),.rsp_error(ata_error),.*);
 generate if(CMOS_ENABLE)begin:nvram
  pcs286_cmos_io #(.QUIET_CYCLES(CMOS_QUIET_CYCLES),.GUEST_SAFE(GUEST_SAFE)) persistent_rtc(.clk(clk),.reset(reset),.rtc_tick(rtc_tick),
   .req_valid(io_valid&&!active&&cmos_selected),.req_ready(cmos_ready),.req_write(io_write),.req_word(io_word),.req_debug(1'b0),
   .req_port(io_port),.req_wdata(io_wdata),.rsp_valid(cmos_valid),.rsp_ready(active&&owner==2&&io_rsp_ready),.rsp_rdata(cmos_data),.rsp_error(cmos_error),
   .uio_start(uio_start),.uio_stop(uio_stop),.uio_abort(uio_abort),.uio_valid(uio_valid),.uio_rx(uio_rx),.uio_tx(cmos_tx),
   .boot_done(cmos_boot_done),.irq8(cmos_irq8),.nmi_mask(cmos_nmi_mask),.calendar_error(cmos_calendar_error),.save_error(cmos_save_error));
 end else begin
  assign cmos_ready=0;assign cmos_valid=0;assign cmos_data=0;assign cmos_error=1;
  assign cmos_tx=0;assign cmos_boot_done=1;assign cmos_irq8=0;assign cmos_nmi_mask=1;assign cmos_calendar_error=0;assign cmos_save_error=0;
 end endgenerate
 always @(posedge clk)begin
  if(reset)begin active<=0;owner<=0;end
  else begin
   if(io_valid&&io_ready)begin active<=1;owner<=selected?2'd1:cmos_selected?2'd2:2'd0;end
   if(io_rsp_valid&&io_rsp_ready)active<=0;
  end
 end
endmodule
