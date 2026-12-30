// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_sidi_cdda with its ring in pcs286_sidi_memory on the SDRAM double,
// while a processor writes and reads main memory above 4 MB (where the video
// memory and the ring must not be) and the scan-out fetches: every pair of
// samples in order, the period, the room answer, silence when the ring is
// empty, and enable low. Bytes arrive every BYTE clocks through a queue of 32.
module sidi_cdda_tb #(parameter integer CLOCKS=100,SIXTEENTHS=9,BYTE=16,SECTORS=40);
 reg clk=0,vclk=0;always #10.4 clk=!clk;always #17.637 vclk=!vclk;
 reg reset_n=0;reg [2:0] vr=0;always @(posedge vclk)vr<={vr[1:0],reset_n};
 reg enable=0,rv=0,rw=0;reg [23:0] ro=0;reg [15:0] rd=0;wire rr,qv,qe,init;wire [15:0] qd;
 reg sv=0;reg [15:0] sa=0;wire sr,sq;wire [127:0] sd;
 wire hold,room,pv,pr,tv,tr,dv,dr;wire [13:0] pa;wire [12:0] ta;wire [15:0] pd,dd;wire signed [15:0] left,right;
 wire [12:0] a;wire [1:0] ba,dqm;wire cke,cs,ras,cas,we;wire [15:0] dq;
 pcs286_sidi_memory memory(.clk(clk),.reset_n(reset_n),.video_clk(vclk),.video_reset_n(vr[2]),.flush(1'b0),.initialized(init),
  .load_valid(1'b0),.load_ready(),.load_word(16'd0),.load_data(16'd0),.req_valid(rv),.req_ready(rr),.req_write(rw),.req_target(2'd0),.req_offset(ro),.req_data(rd[7:0]),
  .req_word(1'b1),.req_data_high(rd[15:8]),.rsp_data_high(qd[15:8]),.rsp_valid(qv),.rsp_ready(1'b1),.rsp_error(qe),.rsp_data(qd[7:0]),
  .host_valid(1'b0),.host_write(1'b0),.host_addr(16'd0),.host_wdata(32'd0),.host_mask(4'd0),.host_ready(),.host_rsp(),.host_rdata(),
  .scan_valid(sv),.scan_addr(sa),.scan_ready(sr),.scan_rsp(sq),.scan_data(sd),.idle(),
  .disc_put(pv),.disc_put_ready(pr),.disc_put_at(pa),.disc_put_data(pd),.disc_take(tv),.disc_take_ready(tr),.disc_take_at(ta),.disc_valid(dv),.disc_right(dr),.disc_data(dd),
  .dram_addr(a),.dram_ba(ba),.dram_dqm(dqm),.dram_cke(cke),.dram_cs_n(cs),.dram_ras_n(ras),.dram_cas_n(cas),.dram_we_n(we),.dram_dq(dq));
 mister_sdram96_model #(.CAS(2)) chip(.clk(!clk),.cke(cke),.cs_n(cs),.ras_n(ras),.cas_n(cas),.we_n(we),.addr(a),.ba(ba),.dqm(dqm),.dq(dq),.inject_error(1'b0));
 // The receive queue: {first, byte}.
 reg [8:0] queue[0:31];integer in=0,out=0,deepest=0;reg valid=0;reg [8:0] head=0;
 always @(posedge clk)begin
  if(valid&&!hold)valid<=0;
  if((!valid||!hold)&&in!=out)begin head<=queue[out%32];valid<=1;out<=out+1;end
  if(in-out>deepest)deepest=in-out;
 end
 pcs286_sidi_cdda #(.CLOCKS(CLOCKS),.SIXTEENTHS(SIXTEENTHS)) dut(.clk(clk),.enable(enable),.fw_valid(valid&&!hold),.fw_sof(head[8]),.fw_data(head[7:0]),.hold(hold),.room(room),
  .put_valid(pv),.put_ready(pr),.put_at(pa),.put_data(pd),.take_request(tv),.take_ready(tr),.take_at(ta),.take_valid(dv),.take_right(dr),.take_data(dd),.left(left),.right(right));
 task send(input first,input [7:0] b);begin
  repeat(BYTE)@(negedge clk);if(in-out>=32)begin $display("FAIL queue full");$fatal(1);end queue[in%32]={first,b};in=in+1;end endtask
 function [15:0] word(input integer n);word=16'(n*40503+((n>>7)*977)+1);endfunction
 integer sent=0,got=0,i,k,s,zeros=0,ticks=0,last=0,full=0;reg running=0,stop=0,checking=0,settle=0;
 task sector;begin
  send(1,8'hd0);repeat(5)send(0,8'hff);
  for(i=0;i<1176;i=i+1)begin send(0,word(sent)&255);send(0,word(sent)>>8);sent=sent+1;end end endtask
 // Each pair as it reaches the outputs, one clock after its right word.
 reg came=0;always @(negedge clk)begin
  came<=dv&&dr;
  if(checking&&came)begin
   if(left!==word(got)||right!==word(got+1))begin $display("FAIL pair %0d: %h %h want %h %h",got/2,left,right,word(got),word(got+1));$fatal(1);end
   got=got+2;end
 end
 // The period, exact over sixteen ticks.
 integer cycle=0;integer at[0:15];always @(negedge clk)begin
  cycle=cycle+1;
  if(dut.tick)begin
   if(ticks>=16&&cycle-at[ticks%16]!=16*CLOCKS+SIXTEENTHS)begin $display("FAIL period %0d",cycle-at[ticks%16]);$fatal(1);end
   at[ticks%16]=cycle;ticks=ticks+1;end
 end
 // Main memory around the old and the new places.
 reg [15:0] mirror[0:1023];reg [31:0] r;integer cpus=0,m;
 function [23:0] place(input [9:0] n);place={n[9:8]==0?4'h4:n[9:8]==1?4'h8:n[9:8]==2?4'hc:4'hf,n[7:6],9'h0,n[5:0],3'b0};endfunction
 initial begin wait(running);for(m=0;m<1024;m=m+1)cpu(1,m,16'(m*7919));
  while(!stop)begin r=$urandom;cpu(r[0],r[10:1],r[31:16]);cpus=cpus+1;end end
 task cpu(input w,input [9:0] n,input [15:0] d);begin
  @(negedge clk);rv=1;rw=w;ro=place(n);rd=d;#1;while(!rr)begin @(negedge clk);#1;end @(negedge clk);rv=0;#1;while(!qv)begin @(negedge clk);#1;end
  if(qe||!w&&qd!==mirror[n])begin $display("FAIL main memory %h: %h want %h",place(n),qd,mirror[n]);$fatal(1);end
  if(w)mirror[n]=d;end endtask
 integer v,scans=0;initial begin wait(running);while(!stop)begin repeat(20)@(negedge vclk);sv=1;sa=16'((scans*4)%4096);#1;
  while(!sr)begin @(negedge vclk);#1;end @(negedge vclk);sv=0;#1;while(!sq)begin @(negedge vclk);#1;end
  for(v=0;v<4;v=v+1)if(sd[32*v+:32]!==32'(sa+v)*32'h01010101)begin $display("FAIL scan %h %h",sa,sd);$fatal(1);end scans=scans+1;end end
 initial begin
  for(k=0;k<4096;k=k+1)begin r=32'(k)*32'h01010101;chip.memory[24'h800000+2*k]=r[15:0];chip.memory[24'h800001+2*k]=r[31:16];end
  repeat(5)@(negedge clk);reset_n=1;while(!init)@(negedge clk);running=1;
  // Not enabled: no room, and a sector is lost.
  repeat(20)@(negedge clk);if(room)begin $display("FAIL room without enable");$fatal(1);end
  sector;repeat(40)@(negedge clk);if(pa!==0||left!==0||right!==0)begin $display("FAIL a sector without enable");$fatal(1);end
  sent=0;enable=1;checking=1;repeat(4)@(negedge clk);if(!room)begin $display("FAIL no room in an empty ring");$fatal(1);end
  for(s=0;s<SECTORS;s=s+1)begin
   while(!room)begin full=full+1;@(negedge clk);end
   sector;repeat(200)@(negedge clk);
   if(sent-got>16384)begin $display("FAIL ring overrun %0d",sent-got);$fatal(1);end
   // Other frames between two sectors do not touch the audio.
   if(s%3==0)begin send(1,8'ha0);repeat(40)send(0,8'h5a);send(1,8'hc0);repeat(7)send(0,8'h00);end
  end
  if(full==0)begin $display("FAIL the ring never filled");$fatal(1);end
  while(got!=sent)@(negedge clk);repeat(3*CLOCKS)@(negedge clk);
  if(left!==0||right!==0)begin $display("FAIL not silent when empty: %h %h",left,right);$fatal(1);end
  // enable low in the middle, then a clean start.
  sector;checking=0;enable=0;repeat(60)@(negedge clk);if(room||left!==0||right!==0)begin $display("FAIL enable low");$fatal(1);end
  enable=1;sent=0;got=0;checking=1;sector;while(got!=sent)@(negedge clk);
  stop=1;repeat(400)@(negedge clk);
  $display("PASS SiDi disc audio: %0d sectors, %0d periods, waited for room %0d clocks, queue at most %0d, %0d processor cycles, %0d fetches",SECTORS+1,ticks,full,deepest,cpus,scans);$finish;
 end
 initial begin #900000000;$display("FAIL time");$fatal(1);end
endmodule
