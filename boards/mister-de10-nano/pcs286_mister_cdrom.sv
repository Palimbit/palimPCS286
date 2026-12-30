// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// An optional ISA card of the PCS 286: a second IDE channel, 170h-177h and
// 376h with IRQ15, with one ATAPI CD-ROM drive (palim_cdrom_atapi_small) as Device
// 0 and no Device 1. 377h is not decoded. 170h is a 16-bit port.
//
// The card sits on the external I/O channel: accesses to its ports stay here
// and the others go on to next_*, one access at a time. present 0 is the slot
// without the card: its ports read FFh, writes are lost and IRQ15 is low. It
// changes only while reset is 1. reset is the bus reset: power-on for the
// drive. The disc stays mounted through it.
//
// The disc comes from two image slots of hps_io (pcs286_mister_cd_image).
// cd_valid is one clk at 44.1 kHz with the samples of the drive's analogue
// output, which are held until the next one.
`timescale 1ns/1ps
module pcs286_mister_cdrom #(parameter integer CLOCK_HZ=48000000,POWER_ON_US=1000,RESET_US=100,HOST_TIMEOUT=56250000)(
 input wire clk,reset,present,
 input wire io_valid,io_write,io_word,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire next_valid,next_write,next_word,output wire [15:0] next_port,next_wdata,
 input wire next_ready,next_rsp_valid,output wire next_rsp_ready,input wire [15:0] next_rdata,input wire [1:0] next_error,
 output wire irq15,
 output wire cd_valid,output wire signed [15:0] cd_left,cd_right,
 // hps_io, service_clk: slots {CD image, CD-ROM}.
 input wire service_clk,input wire [1:0] img_mounted,input wire [63:0] img_size,
 output wire [31:0] sd_lba,output wire [5:0] sd_blk_cnt,output wire [1:0] sd_rd,input wire [1:0] sd_ack,
 input wire [7:0] sd_buff_dout,input wire sd_buff_wr);
 wire command_block=io_port[15:3]==13'h002e,control_block=io_port==16'h0376;
 wire card=command_block||control_block;
 reg owner=0;                           // the access in progress is the card's
 wire drive_ready,drive_rsp_valid,drive_float;wire [15:0] drive_rdata;
 assign next_valid=io_valid&&!card;assign next_write=io_write;assign next_word=io_word;
 assign next_port=io_port;assign next_wdata=io_wdata;assign next_rsp_ready=io_rsp_ready&&!owner;
 assign io_ready=card?!owner&&(!present||drive_ready):next_ready;
 assign io_rsp_valid=owner?!present||drive_rsp_valid:next_rsp_valid;
 assign io_rdata=owner?(!present||drive_float?16'hffff:drive_rdata):next_rdata;
 assign io_error=owner?2'd0:next_error;
 always @(posedge clk)if(reset)owner<=0;
  else if(io_valid&&io_ready&&card)owner<=1;
  else if(io_rsp_valid&&io_rsp_ready)owner<=0;
 wire media_present,media_change,media_raw,sec_req_valid,sec_req_ready,sec_rd_valid,sec_rd_ready,sec_done_valid,sec_done_ready,sec_done_error;
 wire [6:0] media_last_track,toc_addr;wire [19:0] media_leadout,sec_req_lba;wire [80:0] toc_data;wire [15:0] sec_rd_data;
 palim_cdrom_atapi_small #(.CLOCK_HZ(CLOCK_HZ),.DEVICE(0),.SHADOW_DEVICE1(1),.POWER_ON_US(POWER_ON_US),.RESET_US(RESET_US),
  // 8192 words of music, 93 ms: the host may be busy for up to 79 ms.
  .AUDIO_RING_BITS(13)) drive(
  .clk(clk),.reset(reset||!present),.host_reset(1'b0),
  .valid(io_valid&&card&&!owner&&present),.ready(drive_ready),.write(io_write),.cs0(command_block),.cs1(control_block),
  .address(io_port[2:0]),.wdata(io_wdata),.rsp_valid(drive_rsp_valid),.rsp_ready(owner&&io_rsp_ready),
  .rdata(drive_rdata),.rsp_float(drive_float),.rsp_d7_float(),.iocs16(),.intrq(irq15),.intrq_enable(),.active(),
  .media_present(media_present),.media_change(media_change),.media_raw(media_raw),.media_last_track(media_last_track),
  .media_leadout(media_leadout),.toc_addr(toc_addr),.toc_data(toc_data),
  .sec_req_valid(sec_req_valid),.sec_req_ready(sec_req_ready),.sec_req_lba(sec_req_lba),
  .sec_rd_valid(sec_rd_valid),.sec_rd_ready(sec_rd_ready),.sec_rd_data(sec_rd_data),
  .sec_done_valid(sec_done_valid),.sec_done_ready(sec_done_ready),.sec_done_error(sec_done_error),
  .audio_valid(cd_valid),.audio_left(cd_left),.audio_right(cd_right));
 pcs286_mister_cd_image #(.HOST_TIMEOUT(HOST_TIMEOUT)) disc(.clk_sys(service_clk),.img_mounted(img_mounted),.img_size(img_size),
  .sd_lba(sd_lba),.sd_blk_cnt(sd_blk_cnt),.sd_rd(sd_rd),.sd_ack(sd_ack),.sd_buff_dout(sd_buff_dout),.sd_buff_wr(sd_buff_wr),
  .clk(clk),.drive_reset(reset||!present),.media_present(media_present),.media_change(media_change),.media_raw(media_raw),
  .media_last_track(media_last_track),.media_leadout(media_leadout),.toc_addr(toc_addr),.toc_data(toc_data),
  .sec_req_valid(sec_req_valid),.sec_req_ready(sec_req_ready),.sec_req_lba(sec_req_lba),
  .sec_rd_valid(sec_rd_valid),.sec_rd_ready(sec_rd_ready),.sec_rd_data(sec_rd_data),
  .sec_done_valid(sec_done_valid),.sec_done_ready(sec_done_ready),.sec_done_error(sec_done_error));
endmodule
