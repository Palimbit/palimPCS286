// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Authored byte-backend transport. Functional, without silicon timing claims.
`timescale 1ns/1ps
module pcs286_memory_port #(parameter ALLOW_EXTERNAL=0,
 // 1: one address register of 24 bits, which steps to the second byte of a
 // word after the first is planned. Same clocks and results.
 // 2: a word is at an even address and its second byte has the route of the
 // first, one byte further; a word at an odd address is refused. Same clocks,
 // and the same results where the routes of the two bytes agree in that way.
 // 3: as 2, and the backend moves both bytes of a word in one request
 // (backend_word), three clocks less for a word; the external bus
 // (target 2) keeps its two bytes.
 parameter COMPACT=0)(
 input wire clk,reset,
 input wire req_valid,output wire req_ready,
 input wire req_word,req_write,req_fetch,
 input wire [31:0] req_address,input wire [15:0] req_wdata,
 input wire [1:0] req_requester,input wire req_a20,
 input wire hold_request,lock_active,output wire hold_ack,output wire busy,
 output wire rsp_valid,input wire rsp_ready,
 output reg [15:0] rsp_rdata,
 output reg [2:0] rsp_error,
 output reg [1:0] rsp_completed,rsp_attempted,
 output wire [31:0] route_address,output wire [1:0] route_requester,route_operation,
 output wire cpu_a20,
 input wire route_error,input wire [1:0] route_target,
 input wire [23:0] route_offset,input wire [14:0] route_contiguous,
 input wire route_writable,
 output wire backend_valid,input wire backend_ready,
 output wire [1:0] backend_target,output wire [23:0] backend_offset,
 output wire backend_write,output wire [7:0] backend_wdata,
 input wire backend_rsp_valid,output wire backend_rsp_ready,
 input wire backend_error,input wire [7:0] backend_rdata,
 // With COMPACT 3: a word in one request, its second byte on these.
 output wire backend_word,output wire [7:0] backend_wdata_high,input wire [7:0] backend_rdata_high
);
 localparam IDLE=0,PLAN0=1,PLAN1=2,SEND0=3,WAIT0=4,SEND1=5,WAIT1=6,RESP=7;
 reg [2:0] state=IDLE;
 reg [31:0] address=0,address_next=0;
 reg [15:0] data=0;
 reg word_access=0,writing=0,fetching=0,a20=1;
 reg [1:0] requester=0,target0=0;
 reg [23:0] offset0=0,offset1_own=0;
 reg open0=0,open1_own=0;
 reg [1:0] target1_own=0;
 localparam WORDS=COMPACT==3;
 wire [23:0] offset1=COMPACT>=2?{offset0[23:1],1'b1}:offset1_own;
 wire [1:0] target1=COMPACT>=2?target0:target1_own;
 wire open1=COMPACT>=2?open0:open1_own;
 wire second=(state==PLAN1 || state==SEND1 || state==WAIT1);
 // Open bus: an on-board DRAM address in a bank that is not fitted. No RAS is
 // asserted and nothing drives the on-board memory data bus, whose lines have
 // pull-ups (GC101/GC102 data sheet p.13, MD0-MD15): the cycle ends normally,
 // a read returns FFh and a write is lost. It is not an error.
 // A write to the ROM is lost in the same way: a ROM takes nothing from the
 // bus and the 80286 has no input that could tell it, so the cycle ends
 // normally and the ROM keeps its bytes.
 wire open_bus=!route_error && (route_target==3 || writing && !route_writable);
 wire open_byte=second?open1:open0;
 assign busy=state!=IDLE;
 assign hold_ack=!reset && hold_request && !lock_active && state==IDLE;
 assign req_ready=!reset && state==IDLE && (!hold_request || lock_active);
 assign rsp_valid=!reset && state==RESP;
 // Compute the second byte when accepting the request, before the mapper
 // stage. The same PLAN0/PLAN1 protocol and full32-bit wrap are retained.
 assign route_address=COMPACT!=0?{8'b0,address[23:0]}:state==PLAN1?address_next:address;
 assign route_requester=requester;
 assign route_operation=fetching?2'd2:writing?2'd1:2'd0;
 assign cpu_a20=a20;
 assign backend_valid=!reset && (state==SEND0 || state==SEND1) && !open_byte;
 assign backend_target=second?target1:target0;
 assign backend_offset=second?offset1:offset0;
 assign backend_write=writing;
 assign backend_wdata=second?data[15:8]:data[7:0];
 assign backend_word=WORDS && word_access && target0!=2;
 assign backend_wdata_high=data[15:8];
 assign backend_rsp_ready=!reset && (state==WAIT0 || state==WAIT1);
 // 1 invalid, 3 unclaimed, 4 endpoint error.
 wire [2:0] plan_error=route_error || route_contiguous==0 ? 3'd1 :
   (route_target==2 && !ALLOW_EXTERNAL) ? 3'd3 : 3'd0;
 always @(posedge clk) begin
  if(reset)begin
   state<=IDLE;address<=0;address_next<=0;data<=0;word_access<=0;writing<=0;fetching<=0;
   a20<=1;requester<=0;target0<=0;target1_own<=0;offset0<=0;offset1_own<=0;open0<=0;open1_own<=0;
   rsp_rdata<=0;rsp_error<=0;rsp_completed<=0;rsp_attempted<=0;
  end else case(state)
   IDLE:if(req_valid && req_ready)begin
    address<=req_address;if(COMPACT==0)address_next<=req_address+32'd1;data<=req_wdata;word_access<=req_word;
    writing<=req_write;fetching<=req_fetch;requester<=req_requester;a20<=req_a20;
    rsp_rdata<=0;rsp_error<=0;rsp_completed<=0;rsp_attempted<=0;
    if((req_fetch && req_write) || (req_word && req_address>=32'hffffff) ||
       req_address>32'hffffff || req_requester==3 || (COMPACT>=2 && req_word && req_address[0]))begin rsp_error<=1;state<=RESP;end
    else state<=PLAN0;
   end
   PLAN0:begin
    if(plan_error!=0)begin rsp_error<=plan_error;state<=RESP;end
    else begin
     target0<=route_target;offset0<=route_offset;open0<=open_bus;state<=word_access&&!WORDS?PLAN1:SEND0;
     if(COMPACT==1)address[23:0]<=address[23:0]+24'd1;
    end
   end
   PLAN1:begin
    if(COMPACT>=2)state<=SEND0;
    else if(plan_error!=0)begin rsp_error<=plan_error;state<=RESP;end
    else begin target1_own<=route_target;offset1_own<=route_offset;open1_own<=open_bus;state<=SEND0;end
   end
   SEND0,SEND1:if(open_byte)begin
    rsp_completed<=backend_word?2'd2:rsp_completed+1'b1;
    if(!writing)begin
     if(backend_word)rsp_rdata<=16'hffff;
     else if(second)rsp_rdata[15:8]<=8'hff;
     else rsp_rdata[7:0]<=8'hff;
    end
    state<=(!second && word_access && !backend_word)?SEND1:RESP;
   end else if(backend_ready)begin
    rsp_attempted<=backend_word?2'd2:rsp_attempted+1'b1;state<=second?WAIT1:WAIT0;
   end
   WAIT0,WAIT1:if(backend_rsp_valid)begin
    if(backend_error)begin rsp_error<=4;rsp_rdata<=0;state<=RESP;end
    else begin
     rsp_completed<=backend_word?2'd2:rsp_completed+1'b1;
     if(!writing)begin
      if(backend_word)rsp_rdata<={backend_rdata_high,backend_rdata};
      else if(second)rsp_rdata[15:8]<=backend_rdata;
      else rsp_rdata[7:0]<=backend_rdata;
     end
     state<=(!second && word_access && !backend_word)?SEND1:RESP;
    end
   end
   RESP:if(rsp_ready)state<=IDLE;
   default:state<=IDLE;
  endcase
 end
endmodule
