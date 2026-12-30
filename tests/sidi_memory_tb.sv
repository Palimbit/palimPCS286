// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_sidi_memory on the SDRAM double at 48 MHz, CAS 2: random main memory
// and BIOS bytes and words, PVGA1A host cycles and a scan-out fetch every 32 dots, all
// at once, against reference copies. Prints the mean time of each and the
// longest scan-out wait. The upper half of the main memory addresses is at
// F00000h, over the words of the video memory of a 4 MB machine. +n, +wide (locality of the CPU addresses, bytes).
module sidi_memory_tb;
 reg clk=0,vclk=0;always #10.416 clk=!clk;always #17.637 vclk=!vclk;
 // SDRAM pin clock: half a period late, as pcs286_sidi_clocks.
 wire pin_clk=!clk;
 reg reset_n=0;reg [2:0] vr=0;always @(posedge vclk)vr<={vr[1:0],reset_n};
 reg lv=0;reg [15:0] lw=0,ld=0;wire lr,init;
 reg rv=0,rw=0;reg [1:0] rt=0;reg [23:0] ro=0;reg [15:0] rd=0;reg rx=0;wire rr,qv,qe;wire [15:0] qd;
 reg hv=0,hw=0;reg [15:0] ha=0;reg [31:0] hd=0;reg [3:0] hm=0;wire hr,hq;wire [31:0] hx;
 reg sv=0;reg [15:0] sa=0;wire sr,sq;wire [127:0] sd;
 wire [12:0] a;wire [1:0] ba,dqm;wire cke,cs,ras,cas,we;wire [15:0] dq;
 pcs286_sidi_memory dut(.clk(clk),.reset_n(reset_n),.video_clk(vclk),.video_reset_n(vr[2]),.flush(1'b0),.initialized(init),
  .load_valid(lv),.load_ready(lr),.load_word(lw),.load_data(ld),.req_valid(rv),.req_ready(rr),.req_write(rw),.req_target(rt),.req_offset(ro),.req_data(rd[7:0]),.req_word(rx),.req_data_high(rd[15:8]),.rsp_data_high(qd[15:8]),
  .rsp_valid(qv),.rsp_ready(1'b1),.rsp_error(qe),.rsp_data(qd[7:0]),.host_valid(hv),.host_write(hw),.host_addr(ha),.host_wdata(hd),.host_mask(hm),
  .host_ready(hr),.host_rsp(hq),.host_rdata(hx),.scan_valid(sv),.scan_addr(sa),.scan_ready(sr),.scan_rsp(sq),.scan_data(sd),.idle(),
  .disc_put(1'b0),.disc_put_ready(),.disc_put_at(14'd0),.disc_put_data(16'd0),.disc_take(1'b0),.disc_take_ready(),.disc_take_at(13'd0),.disc_valid(),.disc_right(),.disc_data(),
  .dram_addr(a),.dram_ba(ba),.dram_dqm(dqm),.dram_cke(cke),.dram_cs_n(cs),.dram_ras_n(ras),.dram_cas_n(cas),.dram_we_n(we),.dram_dq(dq));
 mister_sdram96_model #(.CAS(2)) chip(.clk(pin_clk),.cke(cke),.cs_n(cs),.ras_n(ras),.cas_n(cas),.we_n(we),.addr(a),.ba(ba),.dqm(dqm),.dq(dq),.inject_error(1'b0));
 function [23:0] far(input [15:0] n);far=n[15]?{8'hf0,n}:{8'h00,n};endfunction
 reg [7:0] ram[0:65535];reg [31:0] vram[0:4095];reg [15:0] rom[0:255];
 integer n,wide,i,k,s1=1,s2=2,s3=3,hosts=0,scans=0,fetches=0,late=0;reg running=0,done=0;
 real t0,cpu_read=0,cpu_write=0,host_time=0,scan_time=0,scan_max=0,th,ts;integer nr=0,nw=0;
 task cpu(input w,x,input [1:0] t,input [23:0] o,input [15:0] d,input [15:0] want);begin
  @(negedge clk);t0=$realtime;rv=1;rw=w;rx=x;rt=t;ro=o;rd=d;#1;while(!rr)begin @(negedge clk);#1;end
  @(negedge clk);rv=0;#1;while(!qv)begin @(negedge clk);#1;end
  if(qe||(!w&&(x?qd!==want:qd[7:0]!==want[7:0])))begin $display("FAIL cpu %h %h: %h want %h error %b",t,o,qd,want,qe);$fatal(1);end
  if(w)begin cpu_write=cpu_write+$realtime-t0;nw=nw+1;end else begin cpu_read=cpu_read+$realtime-t0;nr=nr+1;end
 end endtask
 reg [23:0] at,base=0;reg [7:0] v;reg [31:0] r;
 initial begin
  if(!$value$plusargs("n=%d",n))n=20000;if(!$value$plusargs("wide=%d",wide))wide=65536;
  for(i=0;i<65536;i=i+1)begin ram[i]=8'(i*7);chip.memory[far(16'(i))>>1][(i%2)*8+:8]=ram[i];end
  for(i=0;i<4096;i=i+1)begin vram[i]=$urandom(s3);s3=s3+1;chip.memory[24'h800000+2*i]=vram[i][15:0];chip.memory[24'h800001+2*i]=vram[i][31:16];end
  repeat(5)@(negedge clk);reset_n=1;while(!init)@(negedge clk);
  for(i=0;i<256;i=i+1)begin rom[i]=16'(i*331+5);@(negedge clk);lv=1;lw=16'(i);ld=rom[i];#1;while(!lr)begin @(negedge clk);#1;end @(negedge clk);lv=0;end
  running=1;
  for(i=0;i<n;i=i+1)begin
   r=$urandom(s1);s1=s1+1;
   if(i%256==0)base=r[31:16];
   at=24'((base+r[15:0]%wide)%65536);
   if(r[19:16]==0)cpu(0,0,1,{15'b0,r[8:0]},0,rom[r[8:1]][r[0]*8+:8]);
   else if(r[19:16]==8)cpu(0,1,1,{15'b0,r[8:1],1'b0},0,rom[r[8:1]]);
   else if(r[18:16]<3)begin at[0]=0;v=r[31:24];cpu(1,1,0,far(at[15:0]),{~v,v},0);ram[at[15:0]]=v;ram[at[15:0]+1]=~v;end
   else if(r[18:16]==3)begin v=r[31:24];cpu(1,0,0,far(at[15:0]),{8'hxx,v},0);ram[at[15:0]]=v;end
   else if(r[20])cpu(0,0,0,far(at[15:0]),0,ram[at[15:0]]);
   else cpu(0,1,0,far({at[15:1],1'b0}),0,{ram[at[15:0]|1],ram[at[15:0]&~1]});
  end
  done=1;repeat(400)@(negedge clk);
  for(i=0;i<65536;i=i+1)if(chip.memory[far(16'(i))>>1][(i%2)*8+:8]!==ram[i])begin $display("FAIL memory %h",i);$fatal(1);end
  $display("PASS SiDi memory: read %0.0f ns (%0d), write %0.0f ns (%0d), host %0.0f ns (%0d), scan %0.0f ns mean %0.0f max (%0d), %0d SDRAM reads %0d writes",
   cpu_read/nr,nr,cpu_write/nw,nw,host_time/hosts,hosts,scan_time/scans,scan_max,scans,chip.reads,chip.writes);$finish;
 end
 // PVGA1A host: upper half of the video words, scan-out: all of them.
 reg [31:0] h;
 initial begin wait(running);while(!done)begin
  h=$urandom(s2);s2=s2+1;repeat(h[27:24]*4)@(negedge vclk);
  @(negedge vclk);th=$realtime;hv=1;hw=h[0];if(h[19:18]!=0)ha={5'b0,1'b1,h[13:4]};hd=~h;hm=h[17:14];#1;
  while(!hr)begin @(negedge vclk);#1;end @(negedge vclk);hv=0;#1;while(!hq)begin @(negedge vclk);#1;end
  if(!hw&&hx!==vram[ha])begin $display("FAIL host %h: %h want %h",ha,hx,vram[ha]);$fatal(1);end
  if(hw)for(k=0;k<4;k=k+1)if(hm[k])vram[ha][8*k+:8]=hd[8*k+:8];
  host_time=host_time+$realtime-th;hosts=hosts+1;
 end end
 integer dots=0;always @(posedge vclk)dots<=dots==31?0:dots+1;
 initial begin wait(running);while(!done)begin
  while(dots!=0)@(negedge vclk);ts=$realtime;sv=1;sa=16'((scans*4)%1024);#1;
  while(!sr)begin @(negedge vclk);#1;end @(negedge vclk);sv=0;#1;while(!sq)begin @(negedge vclk);#1;end
  if(sd!=={vram[sa+3],vram[sa+2],vram[sa+1],vram[sa]})begin $display("FAIL scan %h %h",sa,sd);$fatal(1);end
  scan_time=scan_time+$realtime-ts;if($realtime-ts>scan_max)scan_max=$realtime-ts;scans=scans+1;@(negedge vclk);
 end end
endmodule
