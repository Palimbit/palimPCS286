// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Video memory of the PVGA in block
// memory, in the VGA's own clock. Adapted from pcs86_mister_vram_bram
// (Palimbit OlivettiPCS86, MiSTer backend), without its inactive SDRAM pins.
//
// 64K planar words of 32 bits in four banks by address[1:0]: the VGA port
// reads or writes one word with a byte mask; the scan-out port reads the four
// words of a quad at once. A VGA write into the quad being fetched stalls
// only that fetch, so the two ports never read and write the same cells in
// one clock. The contents are not cleared by reset.
`timescale 1ns/1ps
module pcs286_mister_vram(
 input wire clk,reset_n,output wire idle,
 input wire cpu_valid,cpu_write,input wire [15:0] cpu_addr,
 input wire [31:0] cpu_wdata,input wire [3:0] cpu_wmask,
 output wire cpu_ready,output reg cpu_rsp_valid=0,output wire [31:0] cpu_rsp_rdata,
 input wire video_valid,input wire [15:0] video_addr,
 output wire video_ready,output reg video_rsp_valid=0,output wire [127:0] video_rsp_rdata);
 assign cpu_ready=reset_n&&!cpu_rsp_valid;
 wire cpu_accept=cpu_valid&&cpu_ready;
 wire collision=cpu_accept&&cpu_write&&cpu_addr[15:2]==video_addr[15:2];
 assign video_ready=reset_n&&!video_rsp_valid&&video_addr[1:0]==0&&!collision;
 wire video_accept=video_valid&&video_ready;
 reg [1:0] cpu_bank=0;reg was_write=0;
 wire [31:0] cpu_q[0:3];
 assign cpu_rsp_rdata=was_write?32'b0:cpu_q[cpu_bank];
 assign idle=!cpu_rsp_valid&&!video_rsp_valid;
 genvar bank,lane;
 generate for(bank=0;bank<4;bank=bank+1)begin:banks
  for(lane=0;lane<4;lane=lane+1)begin:bytes
   pcs286_mister_vram_byte mem(.clk(clk),.we_a(cpu_accept&&cpu_write&&cpu_addr[1:0]==bank&&cpu_wmask[lane]),
    .addr_a(cpu_addr[15:2]),.data_a(cpu_wdata[lane*8+:8]),.q_a(cpu_q[bank][lane*8+:8]),
    .en_b(video_accept),.addr_b(video_addr[15:2]),.q_b(video_rsp_rdata[bank*32+lane*8+:8]));
  end
 end endgenerate
 always @(posedge clk)begin
  if(!reset_n)begin cpu_rsp_valid<=0;video_rsp_valid<=0;cpu_bank<=0;was_write<=0;end
  else begin
   cpu_rsp_valid<=cpu_accept;video_rsp_valid<=video_accept;
   if(cpu_accept)begin cpu_bank<=cpu_addr[1:0];was_write<=cpu_write;end
  end
 end
endmodule

// One byte lane of one bank: 16K bytes, a read/write port and a read port.
module pcs286_mister_vram_byte(input wire clk,we_a,en_b,input wire [13:0] addr_a,addr_b,
 input wire [7:0] data_a,output reg [7:0] q_a=0,q_b=0);
 (* ramstyle="M10K, no_rw_check" *) reg [7:0] words[0:16383];
 always @(posedge clk)begin
  if(we_a)words[addr_a]<=data_a;
  q_a<=words[addr_a];
 end
 always @(posedge clk)if(en_b)q_b<=words[addr_b];
endmodule
