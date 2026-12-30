// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Initialize backing storage, verify guest.
`timescale 1ns/1ps
module pcs286_mister_video_boot #(parameter integer COUNT=1)(input wire clk,reset_n,initialized,
 output wire request,output wire write,output wire [23:0] address,output wire [15:0] write_data,output wire [1:0] byte_mask,
 input wire ready,done,read_valid,input wire [2:0] read_index,input wire [15:0] read_data,
 output reg complete=0,failed=0);
 localparam BITS=COUNT>1?$clog2(COUNT):1,DEPTH=1<<BITS;
 // Each word of the program carries its address.
 wire [39:0] sparse_word;
 reg [39:0] image[0:DEPTH-1];initial $readmemh("video-boot.hex",image);
 assign sparse_word=image[index];
 localparam CLEAR_SEND=0,CLEAR_WAIT=1,FETCH=2,WRITE_SEND=3,WRITE_WAIT=4,READ_SEND=5,READ_WAIT=6,FINISHED=7;
 reg [3:0] state=CLEAR_SEND;reg [23:0] clearing=0;reg [BITS-1:0] index=0;reg [39:0] command=0;
 reg [3:0] beats=0;reg [15:0] selected=0;reg bad=0;
 assign request=reset_n&&initialized&&!failed&&(state==CLEAR_SEND||state==WRITE_SEND||state==READ_SEND);
 assign write=state!=READ_SEND;
 assign address=state==CLEAR_SEND?clearing:state==READ_SEND?{command[39:19],3'b0}:command[39:16];
 assign write_data=state==CLEAR_SEND?16'b0:command[15:0];
 // Loader owns zero-initialized backing memory exclusively. Sparse missing
 // bytes are defined as zero, so every program write is a complete word.
 assign byte_mask=2'b00;
 always @(posedge clk)begin
  if(!reset_n)begin state<=CLEAR_SEND;clearing<=0;index<=0;command<=0;complete<=0;failed<=0;beats<=0;selected<=0;bad<=0;end
  else if(!failed)case(state)
   CLEAR_SEND:if(request&&ready)state<=CLEAR_WAIT;
   CLEAR_WAIT:if(done)begin
    if(clearing==24'h21ffff)begin clearing<=24'hff0000;state<=CLEAR_SEND;end
    else if(clearing==24'hffffff)state<=FETCH;
    else begin clearing<=clearing+1'b1;state<=CLEAR_SEND;end
   end
   FETCH:begin
    command<=sparse_word;state<=WRITE_SEND;
   end
   WRITE_SEND:if(ready)state<=WRITE_WAIT;
   WRITE_WAIT:if(done)begin beats<=0;selected<=0;bad<=0;state<=READ_SEND;end
   READ_SEND:if(ready)state<=READ_WAIT;
   READ_WAIT:begin
    if(read_valid)begin
     if(beats>=8||read_index!=beats[2:0])bad<=1;
     if(read_index==command[18:16])selected<=read_data;beats<=beats+1'b1;
    end
    if(done)begin
     if(bad||read_valid||beats!=8||selected!=command[15:0])failed<=1;
     else if(index==COUNT-1)begin complete<=1;state<=FINISHED;end
     else begin index<=index+1'b1;state<=FETCH;end
    end
   end
   FINISHED:begin end
  endcase
 end
endmodule
