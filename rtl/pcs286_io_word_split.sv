// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// AT byte-device word I/O: a 16-bit access to an 8-bit port is two byte
// cycles, low byte at the port and high byte at port+1 (IBM AT bus conversion).
// Ports that implement native words bypass the conversion. Byte requests pass
// through combinationally; ENABLE=0 is a wire-through for the strict profile.
`timescale 1ns/1ps
module pcs286_io_word_split #(parameter ENABLE=0,
 // 1: the requester keeps up_write, up_word, up_native, up_port and up_wdata
 // from the request to the end of its response, and they are not copied.
 parameter HELD=0)(input wire clk,reset,
 input wire up_valid,output wire up_ready,input wire up_write,up_word,up_native,
 input wire [15:0] up_port,up_wdata,
 output wire up_rsp_valid,input wire up_rsp_ready,output wire [15:0] up_rdata,output wire [1:0] up_error,
 output wire dn_valid,input wire dn_ready,output wire dn_write,dn_word,
 output wire [15:0] dn_port,dn_wdata,
 input wire dn_rsp_valid,output wire dn_rsp_ready,input wire [15:0] dn_rdata,input wire [1:0] dn_error);
 localparam IDLE=0,LOW_REQ=1,LOW_RSP=2,HIGH_REQ=3,HIGH_RSP=4,REPLY=5;
 reg [2:0] state=IDLE;reg writing=0;reg [15:0] port=0,data=0,reply=0;reg [1:0] failure=0;
 wire convert=ENABLE&&up_word&&!up_native;
 wire through=state==IDLE&&!convert;
 assign up_ready=state==IDLE&&!reset&&(convert?1'b1:dn_ready);
 assign dn_valid=through?up_valid:(state==LOW_REQ||state==HIGH_REQ);
 assign dn_write=through||HELD!=0?up_write:writing;assign dn_word=through?up_word:1'b0;
 wire [15:0] word=HELD!=0?up_wdata:data;
 // The port stays until the answer: the two bytes of 376h and of 3F6h belong to
 // different devices, and the answer is taken from the one the port selects.
 wire high=state==HIGH_REQ||state==HIGH_RSP;
 assign dn_port=HELD!=0?up_port+{15'd0,high}:through?up_port:(high?port+16'd1:port);
 assign dn_wdata=through?up_wdata:(state==HIGH_REQ?{8'b0,word[15:8]}:{8'b0,word[7:0]});
 assign dn_rsp_ready=state==IDLE?up_rsp_ready:(state==LOW_RSP||state==HIGH_RSP);
 assign up_rsp_valid=state==IDLE?dn_rsp_valid:state==REPLY;
 assign up_rdata=state==IDLE?dn_rdata:reply;assign up_error=state==IDLE?dn_error:failure;
 always @(posedge clk)begin
  if(reset)begin state<=IDLE;writing<=0;port<=0;data<=0;reply<=0;failure<=0;end
  else case(state)
   IDLE:if(up_valid&&up_ready&&convert)begin
    if(HELD==0)begin writing<=up_write;port<=up_port;data<=up_wdata;end
    reply<=0;failure<=0;state<=LOW_REQ;end
   LOW_REQ:if(dn_ready)state<=LOW_RSP;
   LOW_RSP:if(dn_rsp_valid)begin reply[7:0]<=dn_rdata[7:0];failure<=dn_error;state<=HIGH_REQ;end
   HIGH_REQ:if(dn_ready)state<=HIGH_RSP;
   HIGH_RSP:if(dn_rsp_valid)begin reply[15:8]<=dn_rdata[7:0];failure<=failure|dn_error;state<=REPLY;end
   REPLY:if(up_rsp_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
