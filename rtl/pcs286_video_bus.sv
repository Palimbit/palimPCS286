// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// PCS286 board path to the PVGA1A: I/O ports and the video memory window.
//
// The board enables the PVGA1A memory interface (EMEM, PVGA1A data sheet
// p.19-8) only for the AT video RAM window 0A0000h-0BFFFFh (IBM 6280070
// p.1-8). The memory strobes of that window are the low-megabyte -SMEMR and
// -SMEMW (6280070 p.1-34), so the full 24-bit address is decoded before the
// chip sees its 20-bit address: 1A0000h and every other address above 1 MB
// never reach the PVGA1A. Inside the window the chip claims or refuses the
// access itself (Miscellaneous Output bit 1, p.19-47; Graphics Miscellaneous
// bits 3:2, p.19-70) and its errors are returned. Outside the window no device
// drives the data bus: reads return FFh and writes are ignored.
//
// With 102h bit 0 clear (video_awake low) the PVGA1A disregards I/O and memory
// operations (PVGA1A data sheet p.19-96): no device drives the data bus, so a
// read returns FFh and a write is lost. Its setup ports are elsewhere.
//
// A 16-bit I/O transfer is two byte transfers, low port first. A word at
// FFFFh would need port 10000h and is refused without a bus cycle.
`timescale 1ns/1ps
module pcs286_video_bus #(
 // 1: a memory write is answered when its cycle is taken; the next cycle for
 // the PVGA1A waits for its end. An error of that write is not reported.
 parameter integer POST_WRITES=0)(input wire clk,reset,video_awake,
 input wire io_valid,io_write,io_word,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 input wire backend_valid,output wire backend_ready,input wire backend_write,input wire [1:0] backend_target,
 input wire [23:0] backend_offset,input wire [7:0] backend_wdata,
 output wire backend_rsp_valid,input wire backend_rsp_ready,output wire backend_error,output wire [7:0] backend_rdata,
 output wire ram_valid,input wire ram_ready,output wire ram_write,output wire [1:0] ram_target,
 output wire [23:0] ram_offset,output wire [7:0] ram_wdata,
 input wire ram_rsp_valid,output wire ram_rsp_ready,input wire ram_error,input wire [7:0] ram_rdata,
 output wire req_valid,req_io,req_write,output wire [19:0] req_addr,output wire [7:0] req_data,
 input wire req_ready,rsp_valid,rsp_error,input wire [7:0] rsp_data,output wire idle);
 localparam [1:0] S_IDLE=2'd0,S_ISSUE=2'd1,S_WAIT=2'd2,S_DONE=2'd3;
 reg [1:0] phase=S_IDLE;
 reg cycle_io=0,cycle_write=0,cycle_word=0,high_byte=0,failed=0;
 reg [19:0] cycle_addr=0;reg [15:0] cycle_data=0,result=0;
 // Target 2 is the I/O channel memory space; the others are memory: 0 and 1
 // board RAM/ROM, 3 a memory card's.
 wire channel_memory=backend_target==2'd2;
 wire emem=backend_offset[23:17]==7'b0000_101;
 reg posted=0;
 wire free=!reset&&phase==S_IDLE&&!posted;
 wire post=POST_WRITES!=0&&!cycle_io&&cycle_write;
 assign io_ready=free;
 assign backend_ready=!reset&&(channel_memory?free&&!io_valid:ram_ready);
 assign ram_valid=!reset&&backend_valid&&!channel_memory;
 assign ram_write=backend_write;assign ram_target=backend_target;
 assign ram_offset=backend_offset;assign ram_wdata=backend_wdata;
 assign ram_rsp_ready=!reset&&backend_rsp_ready&&!channel_memory;
 assign backend_rsp_valid=!reset&&(channel_memory?phase==S_DONE&&!cycle_io:ram_rsp_valid);
 assign backend_error=channel_memory?failed:ram_error;
 assign backend_rdata=channel_memory?result[7:0]:ram_rdata;
 assign io_rsp_valid=!reset&&phase==S_DONE&&cycle_io;
 assign io_rdata=result;assign io_error={1'b0,failed};
 assign req_valid=!reset&&phase==S_ISSUE;
 assign req_io=cycle_io;assign req_write=cycle_write;
 assign req_addr=cycle_addr+{19'd0,high_byte};
 assign req_data=high_byte?cycle_data[15:8]:cycle_data[7:0];
 assign idle=phase==S_IDLE&&!posted;
 always @(posedge clk)
  if(reset)posted<=0;
  else if(phase==S_ISSUE&&req_ready&&post)posted<=1;
  else if(rsp_valid)posted<=0;
 always @(posedge clk)
  if(reset)begin
   phase<=S_IDLE;cycle_io<=0;cycle_write<=0;cycle_word<=0;high_byte<=0;failed<=0;
   cycle_addr<=0;cycle_data<=0;result<=0;
  end else case(phase)
   S_IDLE:if(!posted)begin
    high_byte<=0;failed<=0;result<=0;
    if(io_valid)begin
     cycle_io<=1;cycle_write<=io_write;cycle_word<=io_word;
     cycle_addr<={4'd0,io_port};cycle_data<=io_wdata;
     if(io_word&&(&io_port))begin failed<=1;phase<=S_DONE;end
     else if(!video_awake)begin result<=io_write?16'h0000:io_word?16'hffff:16'h00ff;phase<=S_DONE;end
     else phase<=S_ISSUE;
    end else if(backend_valid&&channel_memory)begin
     cycle_io<=0;cycle_write<=backend_write;cycle_word<=0;
     cycle_addr<=backend_offset[19:0];cycle_data<={8'd0,backend_wdata};
     if(emem&&video_awake)phase<=S_ISSUE;
     else begin result<={8'd0,{8{!backend_write}}};phase<=S_DONE;end
    end
   end
   S_ISSUE:if(req_ready)phase<=post?S_DONE:S_WAIT;
   S_WAIT:if(rsp_valid)begin
    if(rsp_error)begin failed<=1;result<=0;phase<=S_DONE;end
    else begin
     if(!cycle_write)begin
      if(high_byte)result[15:8]<=rsp_data;else result[7:0]<=rsp_data;
     end
     if(cycle_word&&!high_byte)begin high_byte<=1;phase<=S_ISSUE;end
     else phase<=S_DONE;
    end
   end
   S_DONE:if(cycle_io?io_rsp_ready:backend_rsp_ready)phase<=S_IDLE;
  endcase
endmodule
