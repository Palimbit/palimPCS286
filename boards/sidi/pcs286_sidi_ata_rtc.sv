// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The fixed disk (1F0h-1F7h, 3F6h), the DS1287 with the NMI mask of the HT101A
// (70h, 71h) and the way to the video ports, one access at a time.
// The bytes of the DS1287 come from and go to the battery file through the
// battery_* port: while battery_active is high the accesses to 70h and 71h
// wait and the strobes are those of the storage side.
// board_reset: the reset of the machine. It ends the access under way, whose
// answer nobody takes, and resets the drive.
`timescale 1ns/1ps
module pcs286_sidi_ata_rtc(
 input wire clk,reset,board_reset,rtc_tick,
 input wire io_valid,io_write,io_word,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire video_valid,video_write,video_word,output wire [15:0] video_port,video_wdata,
 input wire video_ready,video_rsp_valid,output wire video_rsp_ready,input wire [15:0] video_rdata,input wire [1:0] video_error,
 input wire battery_active,battery_address,battery_write,input wire [7:0] battery_data,
 output wire battery_busy,battery_changed,output wire [5:0] battery_index,output wire [7:0] battery_q,
 output wire irq8,nmi_mask,irq14,input wire media_present,model_40,media_writable,
 output wire block_valid,input wire block_ready,output wire block_write,output wire [31:0] block_lba,
 input wire [7:0] block_read_index,output wire [15:0] block_read_data,
 input wire block_load_valid,input wire [7:0] block_load_index,input wire [15:0] block_load_data,
 input wire block_rsp_valid,output wire block_rsp_ready,input wire block_error);
 localparam [1:0] VIDEO=0,ATA=1,CLOCK=2,DONE=3; // DONE: a write to the clock, or the read of 70h, which has no read path
 reg active=0;reg [1:0] owner=0;
 wire ata=(io_port>=16'h1f0&&io_port<=16'h1f7)||io_port==16'h3f6,clock=io_port[15:1]==15'h0038;
 wire ata_ready,ata_valid;wire [15:0] ata_data;wire [1:0] ata_error;
 assign io_ready=!reset&&!board_reset&&!active&&(ata?ata_ready:clock?!battery_busy&&!battery_active:video_ready);
 // The read acts when the byte is taken.
 assign io_rsp_valid=!reset&&active&&(owner==ATA?ata_valid:owner==CLOCK?!battery_busy&&!battery_active:owner==DONE||video_rsp_valid);
 assign io_rdata=owner==ATA?ata_data:owner==CLOCK?{8'b0,battery_q}:owner==DONE?16'h00ff:video_rdata;
 assign io_error=owner==ATA?ata_error:owner==VIDEO?video_error:2'd0;
 assign video_valid=io_valid&&!active&&!ata&&!clock&&!reset;
 assign video_write=io_write;assign video_word=io_word;assign video_port=io_port;assign video_wdata=io_wdata;
 assign video_rsp_ready=active&&owner==VIDEO&&io_rsp_ready&&!reset;
 wire accept=io_valid&&io_ready;
 wire write_70=accept&&clock&&io_write&&!io_port[0],write_71=accept&&clock&&io_write&&io_port[0];
 assign battery_changed=write_71;
 palim_ds1287 #(.COMPACT(1)) rtc(.clk(clk),.reset(reset),.tick32768(rtc_tick),
  .as_strobe(write_70||battery_address),.wr_strobe(write_71||battery_write),.rd_strobe(io_rsp_valid&&io_rsp_ready&&owner==CLOCK),
  .ad_in(battery_active?battery_data:io_wdata[7:0]),.ad_out(battery_q),.image_address(battery_index),.image_data(),
  .irq(irq8),.uip(),.sqw(),.address(battery_index),.busy(battery_busy));
 palim_ht101a_nmi_mask nmi(.clk(clk),.reset(reset),.write(write_70),.wdata(io_wdata[7]),.mask(nmi_mask));
 pcs286_sidi_ata disk(.clk(clk),.reset(reset),.board_reset(board_reset),.req_valid(io_valid&&!active&&ata),.req_ready(ata_ready),
  .req_write(io_write),.req_word(io_word),.req_debug(1'b0),.req_port(io_port),.req_wdata(io_wdata),
  .rsp_valid(ata_valid),.rsp_ready(active&&owner==ATA&&io_rsp_ready),.rsp_rdata(ata_data),.rsp_error(ata_error),.irq14(irq14),
  .media_present(media_present),.model_40(model_40),.media_writable(media_writable),
  .block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),
  .block_load_index(block_load_index),.block_load_data(block_load_data),.block_rsp_valid(block_rsp_valid),
  .block_rsp_ready(block_rsp_ready),.block_error(block_error));
 always @(posedge clk)begin
  if(reset||board_reset)begin active<=0;owner<=VIDEO;end
  else begin
   if(accept)begin active<=1;owner<=ata?ATA:!clock?VIDEO:io_write||!io_port[0]?DONE:CLOCK;end
   if(io_rsp_valid&&io_rsp_ready)active<=0;
  end
 end
endmodule
