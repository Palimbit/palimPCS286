// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// The 80286 local bus as the board sees it: one Ts (bus_phase 1) and one or
// more Tc (bus_phase 2), each one processor clock; READY ends a Tc.
// bus_kind 0 code, 1 memory read, 2 memory write, 3 I/O read, 4 I/O write;
// 5 halt, 6 shutdown move no data and end without READY (HWR 3-23); the
// bridge does not answer them.
// EARLY_READY (default off; a board option, not a chip rule) lets the CPU take
// a memory reply in the clock it arrives instead of one clock later: with a
// fast backend that is one wait state fewer per memory bus cycle.
// io_waits: the least number of wait states (Tc before the one that ends the
// cycle) of the I/O cycle in progress, counted in processor clocks, so that
// they last longer when the HT101A halves the clock. A device that takes
// longer adds its own.
module pcs286_cpu_bridge # (parameter RAM_MIB=2,CONTROL_IO_ENABLE=0,DMA_ENABLE=0,ALLOW_EXTERNAL=0,EARLY_READY=0,RUNTIME_RAM=0,
 // pcs286_memory COMPACT. With 2 no word leaves at an odd address: the bus
 // cycles of the processor and of the DMA are refused or even before.
 COMPACT=0,
 // 0: io_waits is not used and an I/O cycle lasts what its device takes.
 IO_WAIT_STATES=1)(
 input wire [2:0] ram_mib,
 input wire [2:0] rsel, // HT101A RSEL2..0
 input wire clk,reset,cpu_ce,
 input wire bus_valid,input wire [1:0] bus_phase,bus_be,
 input wire [23:0] bus_address,input wire [15:0] bus_wdata,input wire [2:0] bus_kind,
`ifdef PCS286_SIDI_CPU_16
 // A memory cycle starts in its Ts, in the clock after the address appears,
 // and not at the end of it: no wait state from a fast backend.
 input wire start_in_ts,
`endif
 input wire [3:0] io_waits,
 output wire cpu_ready,output wire cpu_error,output wire [15:0] cpu_rdata,
 input wire cpu_a20,input wire lock_active,hold_request,output wire hold_ack,
 output wire backend_valid,input wire backend_ready,
 output wire [1:0] backend_target,output wire [23:0] backend_offset,
 output wire backend_write,output wire [7:0] backend_wdata,
 input wire backend_rsp_valid,output wire backend_rsp_ready,
 input wire backend_error,input wire [7:0] backend_rdata,
 output wire backend_word,output wire [7:0] backend_wdata_high,input wire [7:0] backend_rdata_high,
 output wire control_valid,input wire control_ready,
 output wire control_write,control_word,output wire [15:0] control_port,control_wdata,
 input wire control_rsp_valid,output wire control_rsp_ready,
 input wire [15:0] control_rdata,input wire [1:0] control_error,
 output wire bridge_idle,
 input wire dma_valid,output wire dma_ready,input wire dma_word,dma_write,
 input wire [31:0] dma_address,input wire [15:0] dma_wdata,
 output wire dma_rsp_valid,input wire dma_rsp_ready,output wire [15:0] dma_rdata,output wire [2:0] dma_error
);
 localparam IDLE=0,ISSUE=1,WAITING=2,COMPLETE=3;
 reg [1:0] state=IDLE,be=0;
 reg [23:0] address=0;reg [15:0] data=0,reply=0;
 reg io=0,writing=0,fetching=0,word_access=0,failure=0,a20=1;
 reg dma_active=0;
 reg [3:0] waited=0;reg io_waiting=0; // Tc of the I/O cycle that ended without READY
 wire io_ready,io_rsp_valid,mem_ready,mem_rsp_valid,busy,local_io_ready,local_io_valid;
 wire [15:0] io_rdata,mem_rdata,local_io_data;
 wire [1:0] io_error,completed,attempted,local_io_error;
 wire [2:0] mem_error;
 wire selected_control=CONTROL_IO_ENABLE&&io;
 assign control_valid=state==ISSUE&&selected_control;
 assign control_write=writing;assign control_word=word_access;
 assign control_port=address[15:0];assign control_wdata=data;
 assign control_rsp_ready=state==WAITING&&selected_control;
 assign io_ready=selected_control?control_ready:local_io_ready;
 assign io_rsp_valid=selected_control?control_rsp_valid:local_io_valid;
 assign io_rdata=selected_control?control_rdata:local_io_data;
 assign io_error=selected_control?control_error:local_io_error;
`ifdef PCS286_SIDI_CPU_16
 wire start=cpu_ce||start_in_ts&&bus_kind<3;
`else
 wire start=cpu_ce;
`endif
 wire dma_path=DMA_ENABLE&&(dma_active||(state==IDLE&&dma_valid));
 assign dma_ready=DMA_ENABLE&&state==IDLE&&!dma_active&&mem_ready;
 assign dma_rsp_valid=DMA_ENABLE&&dma_active&&mem_rsp_valid;
 assign dma_rdata=mem_rdata;assign dma_error=mem_error;
 assign bridge_idle=state==IDLE&&!busy&&!dma_active;
 wire early=EARLY_READY!=0&&state==WAITING&&!io&&!dma_active&&mem_rsp_valid;
 wire [15:0] cpu_reply=early?mem_rdata:reply;
 assign cpu_ready=(state==COMPLETE&&!io_waiting||early) && bus_valid && bus_phase==2;
 assign cpu_error=cpu_ready && (early?mem_error!=0:failure);
 assign cpu_rdata=be==2?{cpu_reply[7:0],8'b0}:cpu_reply;
 pcs286_memory #(.RAM_MIB(RAM_MIB),.ALLOW_EXTERNAL(ALLOW_EXTERNAL),.RUNTIME_RAM(RUNTIME_RAM),.COMPACT(COMPACT)) memory(.ram_mib(ram_mib),.rsel(rsel),
  .clk(clk),.reset(reset),.io_valid(state==ISSUE&&io&&!selected_control),.io_ready(local_io_ready),
  .io_write(writing),.io_word(word_access),.io_debug(1'b0),.io_port(address[15:0]),.io_wdata(data),
  .io_rsp_valid(local_io_valid),.io_rsp_ready(state==WAITING&&io&&!selected_control),.io_rdata(local_io_data),.io_error(local_io_error),
  .req_valid(dma_path?(dma_valid&&!dma_active):(state==ISSUE&&!io)),.req_ready(mem_ready),
  .req_word(dma_path?dma_word:word_access),.req_write(dma_path?dma_write:writing),
  .req_fetch(dma_path?1'b0:fetching),.req_address(dma_path?dma_address:{8'b0,address}),
  .req_wdata(dma_path?dma_wdata:data),.req_requester(dma_path?2'd1:2'd0),.req_a20(a20),
  .hold_request(hold_request),.lock_active(lock_active),.hold_ack(hold_ack),.busy(busy),
  .rsp_valid(mem_rsp_valid),.rsp_ready(dma_active?dma_rsp_ready:(state==WAITING&&!io)),.rsp_rdata(mem_rdata),.rsp_error(mem_error),
  .rsp_completed(completed),.rsp_attempted(attempted),
  .backend_valid(backend_valid),.backend_ready(backend_ready),.backend_target(backend_target),
  .backend_offset(backend_offset),.backend_write(backend_write),.backend_wdata(backend_wdata),
  .backend_rsp_valid(backend_rsp_valid),.backend_rsp_ready(backend_rsp_ready),
  .backend_error(backend_error),.backend_rdata(backend_rdata),
  .backend_word(backend_word),.backend_wdata_high(backend_wdata_high),.backend_rdata_high(backend_rdata_high));
 // synthesis translate_off
 // The two owners never meet: no Ts of the CPU while a DMA request waits or a
 // DMA cycle runs (it would be lost), and no DMA request during a CPU cycle.
 always @(posedge clk)if(DMA_ENABLE&&!reset)begin
  if(cpu_ce&&bus_valid&&bus_phase==1&&(dma_valid||dma_active))$fatal(1,"bridge: CPU cycle during a DMA cycle");
  if(dma_valid&&(state!=IDLE||bus_valid))$fatal(1,"bridge: DMA request during a CPU cycle");
 end
 // synthesis translate_on
 always @(posedge clk) begin
  if(reset)begin state<=IDLE;be<=0;address<=0;data<=0;reply<=0;
   io<=0;writing<=0;fetching<=0;word_access<=0;failure<=0;a20<=1;dma_active<=0;waited<=0;io_waiting<=0;end
  else begin
   if(DMA_ENABLE&&dma_valid&&dma_ready)dma_active<=1;
   if(dma_active&&mem_rsp_valid&&dma_rsp_ready)dma_active<=0;
   if(state==IDLE)begin waited<=0;io_waiting<=IO_WAIT_STATES!=0&&(bus_kind==3||bus_kind==4);end
   else if(io_waiting)begin
    if(cpu_ce&&bus_valid&&bus_phase==2)waited<=waited+1'b1;
    if(waited>=io_waits)io_waiting<=0;
   end
   case(state)
   IDLE:if(!dma_path&&start&&bus_valid&&bus_phase==1&&bus_kind<5)begin
    be<=bus_be;address<=bus_address;data<=bus_be==2?{8'b0,bus_wdata[15:8]}:bus_wdata;
    io<=bus_kind==3||bus_kind==4;writing<=bus_kind==2||bus_kind==4;
    fetching<=bus_kind==0;word_access<=bus_be==3;reply<=0;failure<=0;a20<=cpu_a20;
    if(bus_be==0 || (bus_be==3 && bus_address[0]) ||
       (bus_be==1 && bus_address[0]) || (bus_be==2 && !bus_address[0]) ||
       ((bus_kind==3||bus_kind==4) && |bus_address[23:16]))begin failure<=1;state<=COMPLETE;end
    else state<=ISSUE;
   end
   ISSUE:if(io?io_ready:mem_ready)state<=WAITING;
   WAITING:if(io?io_rsp_valid:mem_rsp_valid)begin
    reply<=io?io_rdata:mem_rdata;failure<=io?(io_error!=0):(mem_error!=0);
    state<=early&&cpu_ce&&bus_valid&&bus_phase==2?IDLE:COMPLETE;
   end
   COMPLETE:if(!io_waiting&&cpu_ce&&bus_valid&&bus_phase==2)state<=IDLE;
  endcase
  end
 end
endmodule
