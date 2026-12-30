// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Authored SDR SDRAM test double for the
// MiSTer memory clock: BL8 sequential reads, CL3 by default (MRS 233h; CL2
// with 223h), single writes.
// Not a vendor model and not a silicon certification. Unlike the 28 MHz
// tick-counting double it checks intervals in nanoseconds and makes the data
// bus invalid outside the access/hold window, so a wrong capture edge or pin
// clock phase fails in simulation.
//
// Limits (AS4C32M16SB-7, data sheet Rev. 1.4, table 16): tRCD 21, tRP 21, tRAS 42,
// tRC and tRFC 63, tWR 14, tMRD two clocks, power-up 200 us, refresh gap at
// most 15.6 us (two nominal periods), tAC 5.4 at CL3 (6.0 at CL2), tOH 2.5,
// command setup 1.5 and hold 0.8 ns around the SDRAM clock edge.
`timescale 1ns/1ps
module mister_sdram96_model #(parameter integer CAS=3,parameter real T_AC=CAS==3?5.4:6.0,T_OH=2.5,T_SETUP=1.5,T_HOLD=0.8)(
 input wire clk,input wire cke,input wire cs_n,ras_n,cas_n,we_n,
 input wire [12:0] addr,input wire [1:0] ba,dqm,
 inout wire [15:0] dq,input wire inject_error);
 reg [15:0] memory[0:16777215];
 reg [12:0] row[0:3];reg [3:0] opened=0;
 real last_active[0:3],last_pre[0:3],last_write[0:3];
 real last_refresh=-1000.0,last_mode=-1000.0,last_edge=0.0,period=0.0,last_change=-1000.0;
 integer refs=0,reads=0,writes=0,edges_since_mode=1000,i;
 reg mode_set=0;reg [23:0] read_address=0;
 integer pending=0,remaining=0,offset=0;
 reg [15:0] out=16'hxxxx;reg [1:0] enable=0;reg [1:0] dqm_previous=0;
 wire [23:0] location={ba,row[ba],addr[8:0]};
 assign dq[7:0]=enable[0]?out[7:0]:8'hzz;assign dq[15:8]=enable[1]?out[15:8]:8'hzz;
 initial for(i=0;i<4;i=i+1)begin last_active[i]=-1000.0;last_pre[i]=-1000.0;last_write[i]=-1000.0;end
 // Command, address and mask pins must be stable around the SDRAM edge.
 always @(cs_n or ras_n or cas_n or we_n or addr or ba or dqm)last_change=$realtime;
 wire [3:0] command={cs_n,ras_n,cas_n,we_n};
 reg [15:0] word;
 always @(posedge clk)if(cke)begin
  if($realtime-last_change<T_SETUP&&$realtime>100.0)$fatal(1,"SDRAM input setup %0.3f ns",$realtime-last_change);
  period=$realtime-last_edge;last_edge=$realtime;
  if(edges_since_mode<1000)edges_since_mode=edges_since_mode+1;
  // Previous beat stays valid for tOH, then the bus is unknown until tAC.
  if(enable!=0)begin out<=#(T_OH) 16'hxxxx;end
  if(pending>0)begin pending=pending-1;if(pending==0)begin remaining=8;offset=0;end end
  if(remaining>0)begin
   word=memory[(read_address&24'hfffff8)|((read_address+24'(offset))&24'h7)]^(inject_error?16'h0001:16'h0000);
   // DQM read latency is two clocks: the mask sampled one edge before launch.
   enable<=#(T_OH) ~dqm_previous;out<=#(T_AC) word;
   remaining=remaining-1;offset=offset+1;
  end else if(enable!=0)enable<=#(T_AC) 2'b00;
  dqm_previous=dqm;
  if(mode_set&&$realtime-last_refresh>15600.0)$fatal(1,"Refresh overdue %0.1f ns",$realtime-last_refresh);
  if(!cs_n)case({ras_n,cas_n,we_n})
   3'b010:for(i=0;i<4;i=i+1)if(addr[10]||ba==2'(i))begin
     // CL2: PRECHARGE may coincide with the launch of the last beat.
     if(pending!=0||remaining!=0)$fatal(1,"Precharge truncates burst");
     if(opened[i]&&$realtime-last_active[i]<42.0)$fatal(1,"tRAS %0.1f ns",$realtime-last_active[i]);
     if($realtime-last_write[i]<14.0)$fatal(1,"tWR %0.1f ns",$realtime-last_write[i]);
     opened[i]=0;last_pre[i]=$realtime;
    end
   3'b001:begin
    if(opened!=0)$fatal(1,"Refresh with open bank");
    for(i=0;i<4;i=i+1)if($realtime-last_pre[i]<21.0)$fatal(1,"tRP before refresh");
    if(refs>0&&$realtime-last_refresh<63.0)$fatal(1,"tRFC %0.1f ns",$realtime-last_refresh);
    last_refresh=$realtime;refs=refs+1;
   end
   3'b000:begin
    if(refs!=8||addr!=(CAS==3?13'h233:13'h223)||opened!=0)$fatal(1,"Bad mode/init refs%0d addr%h",refs,addr);
    if($realtime<200000.0)$fatal(1,"Power-up wait too short");
    if($realtime-last_refresh<63.0)$fatal(1,"tRFC before mode");
    mode_set=1;last_mode=$realtime;edges_since_mode=0;
   end
   3'b011:begin
    if(!mode_set||edges_since_mode<2)$fatal(1,"Active before mode/tMRD");
    if(opened[ba])$fatal(1,"ACTIVE on open bank");
    if($realtime-last_pre[ba]<21.0)$fatal(1,"tRP %0.1f ns",$realtime-last_pre[ba]);
    if($realtime-last_active[ba]<63.0)$fatal(1,"tRC %0.1f ns",$realtime-last_active[ba]);
    if($realtime-last_refresh<63.0)$fatal(1,"tRFC before active");
    row[ba]=addr;opened[ba]=1;last_active[ba]=$realtime;
   end
   3'b100:begin
    if(!opened[ba]||$realtime-last_active[ba]<21.0)$fatal(1,"Write before active/tRCD");
    if(pending!=0||remaining!=0||enable!=0)$fatal(1,"Write during read data");
    if(!dqm[0])begin if(^dq[7:0]===1'bx)$fatal(1,"Invalid write data");memory[location][7:0]=dq[7:0];end
    if(!dqm[1])begin if(^dq[15:8]===1'bx)$fatal(1,"Invalid write data");memory[location][15:8]=dq[15:8];end
    last_write[ba]=$realtime;writes=writes+1;
   end
   3'b101:begin
    if(!opened[ba]||$realtime-last_active[ba]<21.0)$fatal(1,"Read before active/tRCD");
    if(pending!=0||remaining!=0||addr[2:0]!=0)$fatal(1,"Unsupported pipelined/unaligned read");
    // First beat launched CAS-1 SDRAM edges after READ, valid tAC later.
    pending=CAS-1;read_address=location;reads=reads+1;
   end
   default:begin end
  endcase
 end
 // Hold: pins must not move for T_HOLD after an edge that samples them.
 always @(cs_n or ras_n or cas_n or we_n or addr or ba or dqm)
  if($realtime-last_edge<T_HOLD&&$realtime>100.0&&cke)$fatal(1,"SDRAM input hold %0.3f ns",$realtime-last_edge);
endmodule
