// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// The scan-out port of pcs286_sidi_memory at the rate of 640x400 in 256
// colours, with groups in a row, repeated groups and jumps, host writes and
// reads in the same words and main memory reads that miss the cache. Each half
// word of a group must be one the SDRAM held at some time from the request on:
// a write that was in the SDRAM before the request may not be missing. The
// data are taken one video_clk after scan_rsp, as the PVGA1A does.
// +n groups, +seed, +period (video_clk, ps), +host and +main (0 none), +rate
// (1: no gap between groups in a row; the mean time of a group is checked).
module sidi_read_ahead_tb;
 integer n,seed,period,host,main,rate;reg clk=0,vclk=0,up=0;always #10.396 clk=!clk;
 initial begin if(!$value$plusargs("period=%d",period))period=39683;#3 forever #(period/2000.0) vclk=!vclk;end
 reg [2:0] cu=0,vu=0;always @(posedge clk)cu<={cu[1:0],up};always @(posedge vclk)vu<={vu[1:0],up};
 reg hv=0,hw=0;reg [15:0] ha=0;reg [31:0] hd=0;reg [3:0] hm=0;wire hr,hq;wire [31:0] hx;
 reg sv=0;reg [15:0] sa=0;wire sr,sq;wire [127:0] sd;reg rv=0;reg [23:0] ro=0;wire rr,qv,init;
 wire [12:0] a;wire [1:0] ba,dqm;wire cs,ras,cas,we;wire [15:0] dq;
 pcs286_sidi_memory dut(.clk(clk),.reset_n(cu[2]),.video_clk(vclk),.video_reset_n(vu[2]),.flush(1'b0),.initialized(init),
  .load_valid(1'b0),.load_ready(),.load_word(16'd0),.load_data(16'd0),.req_valid(rv),.req_ready(rr),.req_write(1'b0),.req_target(2'd0),.req_offset(ro),.req_data(8'd0),.req_word(1'b1),.req_data_high(8'd0),.rsp_data_high(),
  .rsp_valid(qv),.rsp_ready(1'b1),.rsp_error(),.rsp_data(),.host_valid(hv),.host_write(hw),.host_addr(ha),.host_wdata(hd),.host_mask(hm),
  .host_ready(hr),.host_rsp(hq),.host_rdata(hx),.scan_valid(sv),.scan_addr(sa),.scan_ready(sr),.scan_rsp(sq),.scan_data(sd),.idle(),
  .disc_put(1'b0),.disc_put_ready(),.disc_put_at(14'd0),.disc_put_data(16'd0),.disc_take(1'b0),.disc_take_ready(),.disc_take_at(13'd0),.disc_valid(),.disc_right(),.disc_data(),
  .dram_addr(a),.dram_ba(ba),.dram_dqm(dqm),.dram_cke(),.dram_cs_n(cs),.dram_ras_n(ras),.dram_cas_n(cas),.dram_we_n(we),.dram_dq(dq));
 // SDRAM, CAS 2, bursts of eight, its clock half a period late. The video
 // memory keeps its last four values with the time of each.
 reg [15:0] now[0:131071],old1[0:131071],old2[0:131071],old3[0:131071];real t1[0:131071],t2[0:131071],t3[0:131071];
 reg [12:0] row[0:3];reg [23:0] at=0;reg [3:0] left=0;reg first=0,drive=0;reg [15:0] q=0,w;integer x,writes=0,reads=0;
 assign dq=drive?q:16'hzzzz;
 always @(negedge clk)begin
  first<=0;drive<=0;
  if(first||left!=0)begin q<=at[23]&&at[22:17]==0?now[at[16:0]]:16'h0;drive<=1;at[2:0]<=at[2:0]+3'd1;left<=first?4'd7:left-4'd1;end
  if(!cs)case({ras,cas,we})
   3'b011:row[ba]<=a;
   3'b101:begin first<=1;at<={ba,row[ba],a[8:0]};reads=reads+1;end
   3'b100:begin x={row[ba][7:0],a[8:0]};w=now[x];if(!dqm[0])w[7:0]=dq[7:0];if(!dqm[1])w[15:8]=dq[15:8];writes=writes+1;
    old3[x]=old2[x];t3[x]=t2[x];old2[x]=old1[x];t2[x]=t1[x];old1[x]=now[x];t1[x]=$realtime;now[x]=w;end
   default:begin end
  endcase
 end
 function integer r(input integer m);r=$unsigned($random(seed))%m;endfunction
 integer runs,i,k,h,m,given=0,running=0,done=0,fresh=0;reg [13:0] group=0;real ts,t0,total;reg [127:0] got;reg ok;
 initial begin
  if(!$value$plusargs("n=%d",n))n=20000;if(!$value$plusargs("seed=%d",seed))seed=1;if(!$value$plusargs("host=%d",host))host=1;
  if(!$value$plusargs("main=%d",main))main=1;if(!$value$plusargs("rate=%d",rate))rate=0;if(!$value$plusargs("runs=%d",runs))runs=0;
  for(i=0;i<131072;i=i+1)begin now[i]=16'(i*331+(i>>7));old1[i]=0;old2[i]=0;old3[i]=0;t1[i]=0;t2[i]=0;t3[i]=0;end
  repeat(5)@(negedge clk);up=1;while(!init)@(negedge clk);repeat(400)@(negedge clk);running=1;t0=$realtime;
  for(i=0;i<n;i=i+1)begin
   if(rate==0)begin m=r(32);if(m==0)group=14'(r(16384));else if(m==1)group=14'(r(64));else if(m==2)group=group-14'd1;if(m>15)repeat(r(m==31?400:24))@(negedge vclk);end
   if(runs!=0&&i!=0&&i%runs==0)group=group+14'd97;
   // One dot to take the answer and three until the next request.
   repeat(4)@(negedge vclk);
   ts=$realtime;sv=1;sa={group,2'b0};#1;while(!sr)begin @(negedge vclk);#1;end
   @(negedge vclk);sv=0;sa=16'hxxxx;#1;while(!sq)begin @(negedge vclk);#1;end
   @(posedge vclk);got=sd;
   for(k=0;k<8;k=k+1)begin x={group,3'(k)};w=got[16*k+:16];
    ok=w===now[x]||w===old1[x]&&t1[x]>ts||w===old2[x]&&t2[x]>ts||w===old3[x]&&t3[x]>ts;
    if(!ok)begin $display("FAIL group %h half %0d: %h, memory %h, before %h until %0.0f; asked at %0.0f",group,k,w,now[x],old1[x],t1[x],ts);$fatal(1);end
    if(t1[x]>ts-3000.0&&t1[x]>0)fresh=fresh+1;
   end
   group=group+1'b1;given=given+1;
  end
  total=($realtime-t0)/(period/1000.0)/n;done=1;
  if(rate!=0&&runs==0&&total>=16.0)begin $display("FAIL %0.2f dots a group",total);$fatal(1);end
  if(runs!=0&&reads!=n)begin $display("FAIL %0d reads for %0d groups in runs of %0d",reads,n,runs);$fatal(1);end
  if(rate==0&&host!=0&&fresh<n/50)begin $display("FAIL only %0d half words written shortly before",fresh);$fatal(1);end
  if(host!=0&&writes<n/4)begin $display("FAIL only %0d writes",writes);$fatal(1);end
  $display("PASS %0d groups, %0.2f dots a group, %0d half words written shortly before, %0d reads %0d writes",given,total,fresh,reads,writes);$finish;
 end
 // Host: near the group being shown, mostly writes, no pause with +rate.
 reg [31:0] g;initial begin h=0;wait(running!=0);while(host!=0&&!done)begin
  @(negedge vclk);g=$urandom;hv=1;hw=rate!=0||g[2:0]!=0;ha={group+14'(g[5:3])-14'd2,g[7:6]};hd=$urandom;hm=rate!=0?4'd1<<g[9:8]:g[13:10];if(hm==0)hm=4'hf;#1;
  while(!hr)begin @(negedge vclk);#1;end @(negedge vclk);hv=0;#1;while(!hq)begin @(negedge vclk);#1;end
  if(rate==0)repeat(g[17:14])@(negedge vclk);
 end end
 initial begin wait(running!=0);while(main!=0&&!done)begin
  if(rate!=0&&host!=0)repeat($urandom%24)@(negedge clk);@(negedge clk);rv=1;ro=ro+24'd4112;ro[23]=0;#1;while(!rr)begin @(negedge clk);#1;end @(negedge clk);rv=0;#1;while(!qv)begin @(negedge clk);#1;end
 end end
 integer still=0,last=0;always @(posedge clk)begin last<=given;still<=running==0||given!=last?0:still+1;if(running!=0&&!done&&still>4000)begin $display("FAIL no answer to group %0d",given);$fatal(1);end end
endmodule
