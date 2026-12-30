// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// CPUHRQ/CPUHLDA of the HT101A (GC101 data sheet p. 5): the bus goes to the
// DMA controllers or to a refresh between two bus cycles of the 80286, which
// gives it with HLDA (docs/bus-hold-arbitration.md, 8.2). One owner per
// tenure; a refresh goes first when both wait (their order on the chip is
// unknown). HOLD stays up until the owner has finished and the last memory
// cycle has answered, and rises again only after HLDA has fallen.
// HOLD stays low during a CPU reset and for RESET_WINDOW processor clocks
// after it (34 CLK, 80286 data sheet 210253 p. 3-91), and no tenure starts
// while a CPU reset waits. A refresh takes one clock here; its length on the
// chip is unknown. A host failure stops the arbiter where it is.
module pcs286_at_arbiter #(parameter RESET_WINDOW=17)(
 input wire clk,reset,cpu_ce,
 input wire request_dma,request_refresh,
 output reg hold=0,input wire hlda,
 input wire bridge_idle,   // no cycle in the bridge, memory backend at rest
 input wire cpu_reset,reset_pending,cpu_fault,
 output wire idle,         // no tenure requested or running
 output wire grant_dma,output reg refresh_ack=0,output reg refdet=0
);
 localparam IDLE=0,REQUEST=1,REFRESH=2,DMA=3,RELEASE=4;
 reg [2:0] state=IDLE;reg [4:0] window;
 assign idle=state==IDLE;
 assign grant_dma=state==DMA&&!cpu_fault;
 always @(posedge clk)begin
  if(reset)begin state<=IDLE;hold<=0;refresh_ack<=0;refdet<=0;window<=RESET_WINDOW;end
  else begin
   refresh_ack<=0;
   if(cpu_reset)window<=RESET_WINDOW;
   else if(cpu_ce&&window!=0)window<=window-1'b1;
   if(!cpu_fault)case(state)
    IDLE:if((request_dma||request_refresh)&&window==0&&!cpu_reset&&!reset_pending)begin state<=REQUEST;hold<=1;end
    REQUEST:if(hlda&&bridge_idle)begin
      if(request_refresh)begin state<=REFRESH;refresh_ack<=1;refdet<=!refdet;end
      else state<=DMA;
     end
    REFRESH:begin state<=RELEASE;hold<=0;end
    DMA:if(!request_dma&&bridge_idle)begin state<=RELEASE;hold<=0;end
    RELEASE:if(!hlda)state<=IDLE;
    default:begin state<=RELEASE;hold<=0;end
   endcase
  end
 end
endmodule
