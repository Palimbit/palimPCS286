// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// One PVGA1A bus cycle at a time from the system clock to the dot clock and
// its answer back. The requester keeps the cycle on s_req_* from the clock it
// is accepted until the answer; a toggle tells the other side, which copies
// the cycle once the toggle has been through two registers. The answer stays
// on s_rsp_* from s_rsp_valid until the next one.
// POST_WRITES: a memory write is answered, with no error, once the other side
// has copied it. The next cycle is copied when that write has ended.
// Reset as in pcs86_bios_transaction_cdc: asserted at once, released in each
// clock, and neither side works until it has seen the other one released.
`timescale 1ns/1ps
module pcs286_sidi_video_crossing #(parameter integer POST_WRITES=0)(
 input wire reset_n,src_clk,dst_clk,
 input wire s_req_valid,s_req_io,s_req_write,input wire [19:0] s_req_addr,input wire [7:0] s_req_data,
 output wire s_req_ready,output reg s_rsp_valid=0,output wire s_rsp_error,output wire [7:0] s_rsp_data,
 output wire m_req_valid,m_req_io,m_req_write,output wire [19:0] m_req_addr,output wire [7:0] m_req_data,
 input wire m_req_ready,m_rsp_valid,m_rsp_error,input wire [7:0] m_rsp_data,
 output wire src_up,dst_up);
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] src_release=0,dst_release=0;
 always @(posedge src_clk or negedge reset_n)
  if(!reset_n)src_release<=0;else src_release<={src_release[0],1'b1};
 always @(posedge dst_clk or negedge reset_n)
  if(!reset_n)dst_release<=0;else dst_release<={dst_release[0],1'b1};
 assign src_up=src_release[1];assign dst_up=dst_release[1];
 reg request_toggle=0,response_toggle=0,source_busy=0,request_seen=0;
 reg [29:0] request_capture=0;reg [8:0] response_hold=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] response_sync=0,request_sync=0,dst_up_sync=0,src_up_sync=0;
 localparam [1:0] IDLE=0,SEND=1,WAIT_RESPONSE=2;
 reg [1:0] state=IDLE;
 assign s_req_ready=src_up && dst_up_sync[1] && !source_busy;
 assign m_req_valid=dst_up && state==SEND;
 assign {m_req_io,m_req_write,m_req_addr,m_req_data}=request_capture;
 assign {s_rsp_error,s_rsp_data}=response_hold;
 wire accepted=m_req_valid && m_req_ready;
 wire posted=POST_WRITES!=0&&!m_req_io&&m_req_write;
 wire response=m_rsp_valid && (state==WAIT_RESPONSE || accepted);
 always @(posedge src_clk or negedge src_release[1])
  if(!src_release[1])begin response_sync<=0;dst_up_sync<=0;source_busy<=0;request_toggle<=0;s_rsp_valid<=0;end
  else begin
   response_sync<={response_sync[0],response_toggle};
   dst_up_sync<={dst_up_sync[0],dst_up};s_rsp_valid<=0;
   if(s_req_valid && s_req_ready)begin request_toggle<=!request_toggle;source_busy<=1;end
   if(source_busy && response_sync[1]==request_toggle)begin s_rsp_valid<=1;source_busy<=0;end
  end
 always @(posedge dst_clk or negedge dst_release[1])
  if(!dst_release[1])begin
   request_sync<=0;src_up_sync<=0;request_seen<=0;response_toggle<=0;request_capture<=0;response_hold<=0;state<=IDLE;
  end else begin
   request_sync<={request_sync[0],request_toggle};
   src_up_sync<={src_up_sync[0],src_up};
   if(state==IDLE && src_up_sync[1] && request_sync[1]!=request_seen)begin
    request_capture<={s_req_io,s_req_write,s_req_addr,s_req_data};request_seen<=request_sync[1];state<=SEND;
    // The other side reads none of these before the toggle.
    if(POST_WRITES!=0&&!s_req_io&&s_req_write)begin response_hold<=0;response_toggle<=request_sync[1];end
   end
   if(accepted)state<=WAIT_RESPONSE;
   if(response)begin
    if(!posted)begin response_hold<={m_rsp_error,m_rsp_data};response_toggle<=request_seen;end
    state<=IDLE;
   end
  end
endmodule
