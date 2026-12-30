// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). CPU byte port with line reuse in the
// CPU clock, in front of the memory clock.
//
// Port contract towards the CPU matches pcs286_backend_cdc; towards the
// memory domain it is the same byte request/reply, plus m_line: the sixteen
// bytes of the burst that served the last read.
//
// Every SDRAM read is an aligned burst of eight halfwords. The last LINES
// bursts are kept here, in the CPU clock, so a later byte of the same line
// is answered at the edge that accepts it, without entering the memory
// domain. A read that misses fetches its line. A write updates a held line,
// is acknowledged at once and is handed to the memory domain, which
// completes it behind the CPU. One further write may wait behind the one in
// flight, so both bytes of a word are taken without stalling; a third write
// or a miss waits, hits do not. Order is preserved: writes leave in the
// order they arrived and a miss is issued only when none is pending.
//
// Coherence: after the loader finishes, this port is the only writer of the
// RAM and ROM windows (CPU and DMA both arrive here; the VGA planes are a
// separate window, rejected here as before). Reset drops all lines. A
// posted write that the memory domain later reports as failed is returned
// as an error with the next reply, so the fault is still fenced.
//
// src_clk (CPU) and dst_clk (memory) come from one PLL with aligned edges
// and dst_clk an integer multiple of src_clk: related clocks, no
// synchronizers. Each side reads only registers of the other. m_line is
// unchanged from the reply until the memory side accepts the next read,
// which this side requests only after taking the line; its hold check into
// src_clk is therefore cut, and its setup stays timed. This is a board transport: it decides how long an access
// takes, not what it returns, and makes no claim about original bus timing.
`timescale 1ns/1ps
module pcs286_mister_ram_front #(parameter integer LINES=4)(input wire reset_n,src_clk,dst_clk,
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output reg rsp_valid=0,input wire rsp_ready,output reg rsp_error=0,output reg [7:0] rsp_data=0,
 output wire m_valid,input wire m_ready,output wire m_write,output wire [1:0] m_target,
 output wire [23:0] m_offset,output wire [7:0] m_data,
 input wire m_rsp,m_error,input wire [7:0] m_rdata,input wire [127:0] m_line,output wire src_up,dst_up);
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] src_release=0,dst_release=0;
 always @(posedge src_clk or negedge reset_n)
  if(!reset_n)src_release<=0;else src_release<={src_release[0],1'b1};
 always @(posedge dst_clk or negedge reset_n)
  if(!reset_n)dst_release<=0;else dst_release<={dst_release[0],1'b1};
 assign src_up=src_release[1];assign dst_up=dst_release[1];
 localparam integer INDEX_BITS=LINES>1?$clog2(LINES):1;
 // Same window rules as the byte client behind this port.
 wire invalid=req_target==2||(req_target==3&&req_offset>=24'h200000)||
  (req_target==1&&(req_write||req_offset>=24'h20000));
 // RAM at 0, the memory of the expanded memory card at 16 MiB, ROM at the top.
 wire [24:0] physical=req_target==1?25'h1fe0000+{1'b0,req_offset}:{req_target==3,req_offset};
 reg [LINES-1:0] valid=0;reg [20:0] tag[0:LINES-1];reg [127:0] line[0:LINES-1];
 reg [INDEX_BITS-1:0] victim=0;
 reg [LINES-1:0] match;reg [127:0] chosen;integer k;
 always @* begin
  chosen=0;
  for(k=0;k<LINES;k=k+1)begin match[k]=valid[k]&&tag[k]==physical[24:4];if(match[k])chosen=chosen|line[k];end
 end
 wire hit=match!=0;
 // Memory side handshake: request level here, acknowledge level there.
 reg request=0,fetching=0,posted=0,late_error=0,queued=0;reg [34:0] hold=0,hold_next=0;reg [24:0] wanted=0;
 reg acknowledge=0,sent=0,reply_error=0,draining=0,write_failed=0;
 // The acknowledgement falls within one CPU cycle of the request falling.
 // Its CPU-clock copy keeps req_ready a function of CPU-clock registers.
 reg acknowledge_seen=0;
 wire memory_free=!request&&!acknowledge_seen;
 assign req_ready=src_up&&!rsp_valid&&!fetching&&
  (invalid||(req_write?!queued:hit||(memory_free&&!queued)));
 integer i;
 always @(posedge src_clk or negedge src_up)
  if(!src_up)begin
   request<=0;fetching<=0;posted<=0;late_error<=0;queued<=0;hold<=0;hold_next<=0;wanted<=0;valid<=0;victim<=0;acknowledge_seen<=0;
   rsp_valid<=0;rsp_error<=0;rsp_data<=0;
  end else begin
   acknowledge_seen<=acknowledge;
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   if(req_valid&&req_ready)begin
    if(invalid)begin rsp_valid<=1;rsp_error<=1;rsp_data<=0;end
    else if(!req_write&&hit)begin
     rsp_valid<=1;rsp_error<=late_error;late_error<=0;rsp_data<=chosen[{physical[3:0],3'b0}+:8];
    end else if(req_write)begin
     for(i=0;i<LINES;i=i+1)if(match[i])line[i][{physical[3:0],3'b0}+:8]<=req_data;
     rsp_valid<=1;rsp_error<=late_error;late_error<=0;rsp_data<=0;
     if(memory_free)begin hold<={req_write,req_target,req_offset,req_data};request<=1;posted<=1;end
     else begin hold_next<={req_write,req_target,req_offset,req_data};queued<=1;end
    end else begin
     hold<={req_write,req_target,req_offset,req_data};wanted<=physical;request<=1;fetching<=1;
    end
   end
   // The waiting write follows as soon as the one in flight is acknowledged.
   if(queued&&memory_free)begin hold<=hold_next;request<=1;posted<=1;queued<=0;end
   if(request&&acknowledge)begin
    request<=0;
    if(posted)begin posted<=0;if(reply_error)late_error<=1;end
    else begin
     fetching<=0;rsp_valid<=1;rsp_error<=reply_error||late_error;late_error<=0;
     rsp_data<=m_line[{wanted[3:0],3'b0}+:8];
     if(!reply_error)begin
      line[victim]<=m_line;tag[victim]<=wanted[24:4];valid[victim]<=1;
      victim<=victim==LINES-1?{INDEX_BITS{1'b0}}:victim+1'b1;
     end
    end
   end
  end
 assign {m_write,m_target,m_offset,m_data}=hold;
 assign m_valid=dst_up&&request&&!acknowledge&&!sent;
 always @(posedge dst_clk or negedge dst_up)
  if(!dst_up)begin acknowledge<=0;sent<=0;reply_error<=0;draining<=0;write_failed<=0;end
  else begin
   // A write is acknowledged when the byte client accepts it, so the second
   // byte of a word can be handed over while the first is still being
   // written; its result is collected afterwards and reported with the next
   // acknowledgement. The byte client serves one operation at a time, so a
   // write's reply always precedes the acceptance of the operation after it.
   if(m_valid&&m_ready)begin
    if(m_write)begin acknowledge<=1;reply_error<=write_failed;write_failed<=0;draining<=1;end
    else sent<=1;
   end
   if(draining&&m_rsp)begin draining<=0;if(m_error)write_failed<=1;end
   if(sent&&m_rsp)begin reply_error<=m_error||write_failed;write_failed<=0;acknowledge<=1;sent<=0;end
   if(acknowledge&&!request)acknowledge<=0;
  end
 // m_rdata is not used: a read reply is taken from m_line.
 wire unused_reply=&{1'b0,m_rdata};
endmodule
