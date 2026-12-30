// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Own BIOS composition of cpu_transaction_cdc: asynchronous assertion and
// local synchronous release. Do not reintroduce the raw other-domain reset
// into CPU synchronous RESET/CE through src_up after its release synchronizer.
// Shared reset_n MUST also cancel the backend. Reset discards an unfinished
// response; it cannot undo a write already committed by that backend.
// Bundled data is held across a round-trip toggle handshake. Constrain BOTH
// payload paths in the final SDC; synchronizing each payload bit is incorrect.
module pcs86_bios_transaction_cdc(
 input wire reset_n,src_clk,dst_clk,
 input wire s_req_valid,s_req_io,s_req_write,s_req_inta,
 input wire [19:0] s_req_addr,input wire [15:0] s_req_data,input wire [1:0] s_req_be,
 output wire s_req_ready,output reg s_rsp_valid=0,s_rsp_error=0,
 output reg [15:0] s_rsp_data=0,
 output wire m_req_valid,output wire m_req_io,m_req_write,m_req_inta,
 output wire [19:0] m_req_addr,output wire [15:0] m_req_data,output wire [1:0] m_req_be,
 input wire m_req_ready,m_rsp_valid,m_rsp_error,input wire [15:0] m_rsp_data,
 output wire src_up,dst_up
);
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] src_release=0,dst_release=0;
 always @(posedge src_clk or negedge reset_n)
  if(!reset_n)src_release<=0;else src_release<={src_release[0],1'b1};
 always @(posedge dst_clk or negedge reset_n)
  if(!reset_n)dst_release<=0;else dst_release<={dst_release[0],1'b1};
 assign src_up=src_release[1];
 assign dst_up=dst_release[1];
 reg request_toggle=0,response_toggle=0,source_busy=0,request_seen=0;
 reg [40:0] request_hold=0,request_capture=0;
 reg [16:0] response_hold=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] response_sync=0,request_sync=0,dst_up_sync=0,src_up_sync=0;
 reg [1:0] state=0;
 localparam IDLE=0,SEND=1,WAIT_RESPONSE=2;
 assign s_req_ready=src_up && dst_up_sync[1] && !source_busy;
 assign m_req_valid=dst_up && src_up_sync[1] && state==SEND;
 assign {m_req_inta,m_req_io,m_req_write,m_req_addr,m_req_data,m_req_be}=request_capture;
 wire accepted=m_req_valid && m_req_ready;
 wire response=m_rsp_valid && (state==WAIT_RESPONSE || accepted);
 always @(posedge src_clk or negedge src_release[1])begin
  if(!src_release[1])begin
   response_sync<=0;dst_up_sync<=0;source_busy<=0;request_toggle<=0;
   request_hold<=0;s_rsp_valid<=0;s_rsp_error<=0;s_rsp_data<=0;
  end else begin
   response_sync<={response_sync[0],response_toggle};
   dst_up_sync<={dst_up_sync[0],dst_up};s_rsp_valid<=0;
   if(s_req_valid && s_req_ready)begin
    request_hold<={s_req_inta,s_req_io,s_req_write,s_req_addr,s_req_data,s_req_be};
    request_toggle<=!request_toggle;source_busy<=1;
   end
   if(source_busy && response_sync[1]==request_toggle)begin
    {s_rsp_error,s_rsp_data}<=response_hold;s_rsp_valid<=1;source_busy<=0;
   end
  end
 end
 always @(posedge dst_clk or negedge dst_release[1])begin
  if(!dst_release[1])begin
   request_sync<=0;src_up_sync<=0;request_seen<=0;response_toggle<=0;
   request_capture<=0;response_hold<=0;state<=IDLE;
  end else begin
   request_sync<={request_sync[0],request_toggle};
   src_up_sync<={src_up_sync[0],src_up};
   if(state==IDLE && src_up_sync[1] && request_sync[1]!=request_seen)begin
    request_capture<=request_hold;request_seen<=request_sync[1];state<=SEND;
   end
   if(accepted)state<=WAIT_RESPONSE;
   if(response)begin
    response_hold<={m_rsp_error,m_rsp_data};response_toggle<=request_seen;state<=IDLE;
   end
  end
 end
endmodule
