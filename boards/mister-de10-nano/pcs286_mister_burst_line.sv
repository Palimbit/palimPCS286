// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). RAM/ROM byte client that also
// returns the whole burst. Same ports, address rules and checks as
// pcs286_burst_byte, plus rsp_line: the sixteen bytes of the aligned BL8
// burst that served the last read, stable from its reply until the next
// read is accepted. pcs286_mister_ram_front keeps those lines in the CPU
// clock; nothing is cached here.
`timescale 1ns/1ps
module pcs286_mister_burst_line(input wire clk,reset_n,initialized,
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output reg rsp_valid=0,rsp_error=0,output reg [7:0] rsp_data=0,output reg [127:0] rsp_line=0,
 output wire request,output reg write=0,output reg [23:0] address=0,output reg [15:0] write_data=0,output reg [1:0] byte_mask=0,
 input wire ready,done,read_valid,input wire [2:0] read_index,input wire [15:0] read_data);
 localparam IDLE=0,SEND=1,WAIT_DATA=2,REJECT=3;
 reg [1:0] state=IDLE;reg [3:0] beats=0;reg [3:0] selected=0;reg bad=0;
 wire invalid=req_target==2||(req_target==3&&req_offset>=24'h200000)||
  (req_target==1&&(req_write||req_offset>=24'h20000));
 wire [24:0] physical=req_target==1?25'h1fe0000+{1'b0,req_offset}:{req_target==3,req_offset};
 assign req_ready=reset_n&&initialized&&state==IDLE;
 assign request=reset_n&&state==SEND;
 always @(posedge clk)begin
  rsp_valid<=0;
  if(!reset_n)begin state<=IDLE;write<=0;address<=0;write_data<=0;byte_mask<=0;rsp_error<=0;rsp_data<=0;beats<=0;selected<=0;bad<=0;end
  else case(state)
   IDLE:if(req_valid&&req_ready)begin
    rsp_error<=0;rsp_data<=0;beats<=0;bad<=0;
    if(invalid)state<=REJECT;
    else begin
     write<=req_write;address<=req_write?physical[24:1]:{physical[24:4],3'b0};
     write_data<={req_data,req_data};byte_mask<=physical[0]?2'b01:2'b10;
     selected<=physical[3:0];state<=SEND;
    end
   end
   SEND:if(ready)state<=WAIT_DATA;
   WAIT_DATA:begin
    if(read_valid)begin
     if(write||beats>=8||read_index!=beats[2:0])bad<=1;
     rsp_line[{read_index,4'b0}+:16]<=read_data;beats<=beats+1'b1;
    end
    if(done)begin
     rsp_valid<=1;rsp_error<=bad||read_valid||(write?beats!=0:beats!=8);
     rsp_data<=write?8'h00:rsp_line[{selected,3'b0}+:8];state<=IDLE;
    end
   end
   REJECT:begin rsp_valid<=1;rsp_error<=1;rsp_data<=0;state<=IDLE;end
  endcase
 end
endmodule
