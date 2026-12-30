// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// The floppy controller of pcs286_slow_devices against pcs286_wd37c65_floppy.
// Each side (slow_fdc_side) has its own controller, host with DMA channel 2,
// and disk image, runs the same operation at its own pace and writes down what
// the host and the disk saw; the two logs must be the same after each
// operation. A service tick (1 us) lasts TICK clocks: 48 on the machine, 12
// here makes the disk four times faster for the program than it is.
// +seed, +steps (random part), +part (0, 3-9 directed, 1 random, 2 keys and
// mouse moves at full rate during transfers, with the times of the requests).
module slow_fdc_side #(parameter ENGINE=0,TICK=12)(input wire clk,reset,storm,
 input wire present,m720,writable,input wire [20:0] bad_address,input wire bad,input integer media_delay);
 reg [7:0] div=0;always @(posedge clk)div<=div==TICK-1?0:div+1'b1;
 wire tick=div==0;
 reg access=0,writing=0;reg [2:0] address=0;reg [7:0] wdata=0;wire idle,done,irq,dreq;wire [7:0] rdata;
 reg dack=0,dend=0,dtc=0;reg [1:0] dtype=0;reg [7:0] dbyte=0;wire ddone;wire [7:0] dread;
 wire mv,mw,mrr;reg mr=0,mrv=0,me=0;reg [7:0] mrd=0;wire [20:0] ma;wire [7:0] mwd;
 generate if(ENGINE)begin:e
  reg kv=0;wire kr;reg [1:0] kk=0;reg [7:0] kd=0;integer kn=0;
  pcs286_slow_devices #(.TIMER_TICKS(TICK==48?125:16)) dut(.clk(clk),.reset(reset),.service_tick(tick),
   .access(access&&idle),.writing(writing),.debug(1'b0),.floppy(1'b1),.address({1'b0,address}),.wdata(wdata),.idle(idle),.done(done),.rdata(rdata),
   .a20(),.reset_level(),.irq1(),.irq12(),.p2(),.input_valid(kv),.input_ready(kr),.input_kind(kk),.input_data(kd),.irq6(irq),.dreq(dreq),
   .dack_valid(dack),.dack_type(dtype),.dack_wdata(dbyte),.dack_done(ddone),.dack_rdata(dread),.dack_end(dend),.dack_tc(dtc),
   .media_present(present),.media_720(m720),.media_writable(writable),
   .media_valid(mv),.media_ready(mr),.media_address(ma),.media_write(mw),.media_wdata(mwd),
   .media_rsp_valid(mrv),.media_rsp_ready(mrr),.media_rdata(mrd),.media_error(me));
  // Keys and mouse packets one after the other.
  always @(posedge clk)begin
   if(kv&&kr)begin kv<=0;kn=kn+1;end
   else if(!kv&&storm)begin kv<=1;kk<=kn[1:0];kd<=kn[1:0]==0?(kn[2]?8'h1c:8'hf0):kn[1:0]==1?{2'b0,kn[5:4],1'b0,kn[8:6]}:8'(kn*29);end
  end
 end else begin:m
  pcs286_wd37c65_floppy #(.CLOCK_HZ(TICK*1_000_000),.MEDIA_TIMEOUT_CLOCKS(4_000_000)) dut(.clk(clk),.reset(reset),
   .access(access&&idle),.writing(writing),.address(address),.wdata(wdata),.idle(idle),.done(done),.rdata(rdata),.irq(irq),.dreq(dreq),.transfer(),
   .dack_valid(dack),.dack_type(dtype),.dack_wdata(dbyte),.dack_done(ddone),.dack_rdata(dread),.dack_end(dend),.dack_tc(dtc),
   .media_present(present),.media_720(m720),.media_writable(writable),
   .media_valid(mv),.media_ready(mr),.media_address(ma),.media_write(mw),.media_wdata(mwd),
   .media_rsp_valid(mrv),.media_rsp_ready(mrr),.media_rdata(mrd),.media_error(me));
  defparam dut.fdc.MISSING_MARK_CLOCKS=400_000;
  // The step time unit is eight times shorter, as the program's timer is.
  if(TICK!=48)always @(negedge clk)if(dut.fdc.ms_count>10&&dut.fdc.ms_count<3500)dut.fdc.ms_count=3500;
 end endgenerate
 // ---- What this side saw.
 reg [31:0] log[0:65535];integer n=0;
 task put(input [31:0] v);begin log[n]=v;n=n+1;end endtask
 // Order and value of every byte count (a rotation would cancel in a sector).
 function automatic [31:0] mix(input [31:0] s,input [31:0] v);mix=((s^v)+32'd1)*32'd16777619;endfunction
 // ---- Disk: a byte by its address, and what was written to it.
 reg [7:0] disk[0:1474559];
 function automatic [7:0] original(input integer a);original=8'((a*37)^(a>>8)^(a>>9)*5^'ha5);endfunction
 integer wait_left=-1;reg [20:0] ha;reg hw;reg [7:0] hd;integer writes=0;reg [31:0] write_sum=0;
 always @(posedge clk)begin
  mr<=0;mrv<=0;
  if(mv&&!mr&&wait_left<0&&!mrv)begin mr<=1;ha<=ma;hw<=mw;hd<=mwd;wait_left<=media_delay;end
  else if(wait_left==0)begin
   wait_left<=-1;mrv<=1;me<=bad&&ha==bad_address;mrd<=8'hee;
   if(!(bad&&ha==bad_address))begin
    if(hw)begin disk[ha]=hd;writes=writes+1;write_sum=mix(mix(write_sum,{11'b0,ha}),{24'b0,hd});end
    else mrd<=(disk[ha]===8'hxx)?original(ha):disk[ha];
   end
  end else if(wait_left>0)wait_left<=wait_left-1;
 end
 // ---- Host.
 reg [7:0] r;
 task io(input w,input [2:0] a,input [7:0] d);begin
  // As on the board, an access is taken in a clock with idle, which a DMA
  // cycle of the same clock takes away.
  @(negedge clk);access=1;writing=w;address=a;wdata=d;#1;while(!idle)begin @(negedge clk);#1;end
  @(negedge clk);access=0;while(!done)@(negedge clk);r=rdata;
 end endtask
 task wr(input [2:0] a,input [7:0] d);io(1,a,d);endtask
 task rd(input [2:0] a);begin io(0,a,0);put({20'h0,1'b0,a,r});end endtask
 // DMA channel 2: count bytes, T/C on the last one, latency in ticks.
 // follow: the host sends sector C2 H0 R1 as the disk has it (1), with byte
 // 100 one more (2) or one less (3), for the scans.
 integer follow=0;
 integer count=0,latency=0,moved=0,taken=0;reg [31:0] sum=0;reg masked=1;
 integer gap=0,gap_max=0,since=0;
 always begin
  @(negedge clk);
  if(dreq&&!masked)begin
   repeat(latency*TICK+$urandom%7)@(negedge clk);
   dack=1;dbyte=follow==0?8'(moved*11+3^(moved>>8)):original(36864+moved)+(moved!=100?8'd0:follow==2?8'd1:follow==3?8'hff:8'd0);while(!ddone)@(negedge clk);
   sum=mix(sum,{24'h0,(dtype==2'b10)?dbyte:dread});
   repeat(1+$urandom%30)@(negedge clk);
   dend=1;dtc=count==1;moved=moved+1;count=count-1;if(count==0)masked=1;
   @(negedge clk);dack=0;dend=0;dtc=0;
  end
 end
 // Time between two requests, for the report.
 reg last_dreq=0;always @(posedge clk)begin
  last_dreq<=dreq;since<=since+1;
  if(dreq&&!last_dreq)begin if(moved>0&&count>0&&since>gap_max)gap_max=since;since<=0;end
 end
 task dma(input [1:0] t,input integer c,input integer l);begin dtype=t;count=c;latency=l;moved=0;sum=0;masked=c==0;end endtask
 // A command and its results. mode 0: wait for the interrupt or the result
 // phase; 1: no result phase (SEEK and others); 2: give up after stop ticks
 // with a reset; 3: non-DMA transfer by status and data register.
 integer limit=2_500_000;integer waited;reg stopped;integer pio;
 task send(input [7:0] d);begin
  waited=0;io(0,4,0);while(r[7:6]!=2'b10&&waited<200)begin io(0,4,0);waited=waited+1;end
  if(waited==200)put(32'hdead0001);else wr(5,d);
 end endtask
 // A seek may end at once: its interrupt comes when it comes.
 task results(input seeking);integer k;begin
  k=0;io(0,4,0);put({24'h40,r});
  while(r[7:4]==4'hd&&k<8)begin io(0,5,0);put({24'h50,r});k=k+1;io(0,4,0);end
  put({24'h41,r});if(!seeking)put({31'h30,irq});
 end endtask
 task command(input [71:0] bytes,input integer len,input integer mode,input integer stop);integer i;begin
  for(i=0;i<len;i=i+1)send(bytes[8*(len-1-i)+:8]);
  if(mode!=1)begin
   waited=0;pio=0;stopped=0;r=0;
   while(!stopped&&waited<limit)begin
    @(negedge clk);waited=waited+1;
    if(mode==2&&waited>=stop*TICK)stopped=1;
    else if(mode==3)begin
     io(0,4,0);waited=waited+8;
     if(r[7]&&r[5])begin
      sum=mix(sum,{31'h0,irq});
      if(latency)repeat(latency*TICK)@(negedge clk);
      if(r[6])begin io(0,5,0);sum=mix(sum,{24'h0,r});end else wr(5,8'(pio*7+1));
      pio=pio+1;
     end else if(r[7:4]==4'hd)stopped=1;
    end else if(irq)stopped=1;
    else if(waited%4096==0)begin io(0,4,0);if(r[7:4]==4'hd)stopped=1;end
   end
   if(waited>=limit)put(32'hdead0002);
   if(mode==2)begin wr(2,8'h18);repeat(3*TICK)@(negedge clk);rd(4);wr(2,8'h1c);waited=0;while(!irq&&waited<100000)begin @(negedge clk);waited=waited+1;end masked=1;
    if(n<65000)n=n;end
   // The interrupt comes within a few clocks of RQM.
   repeat((latency+5)*TICK)@(negedge clk);while(dack)@(negedge clk);repeat(100)@(negedge clk);
   put({31'h31,irq});if(mode!=2)begin put(moved);put(sum);put(pio);put(writes);put(write_sum);end
  end
  if(mode!=2)results(bytes[8*(len-1)+:8]==8'h07||bytes[8*(len-1)+:8]==8'h0f);
 end endtask
 task wait_irq(input integer limit);begin
  waited=0;while(!irq&&waited<limit)begin @(negedge clk);waited=waited+1;end put({31'h32,irq});
 end endtask
 task sense;begin command(8'h08,1,1,0);end endtask
 task probe;begin rd(4);rd(5);rd(2);rd(7);rd(4);put({31'h33,irq});end endtask
 // DACK2 without a request.
 task stray(input [1:0] t);begin
  @(negedge clk);dtype=t;dack=1;while(!ddone)@(negedge clk);put({24'h60,dread});dend=1;dtc=1;@(negedge clk);dack=0;dend=0;dtc=0;
 end endtask
endmodule

module slow_fdc_diff_tb;
 parameter integer TICK=12;
 reg clk=0;always #5 clk=!clk;reg reset=1;
 reg present=0,m720=0,writable=1,bad=0,storm=0;reg [20:0] bad_address=0;integer media_delay=20;
 slow_fdc_side #(.ENGINE(0),.TICK(TICK)) a(.*);
 slow_fdc_side #(.ENGINE(1),.TICK(TICK)) b(.*);
 reg verbose=0;integer i,j,k,seed,steps,part,step=0,compared=0,ops=0;
 task same;integer m;begin
  ops=ops+1;
  for(m=0;m<a.n||m<b.n;m=m+1)if(m>=a.n||m>=b.n||a.log[m]!==b.log[m])begin
   $display("FAIL step %0d operation %0d entry %0d of %0d/%0d at %0t",step,ops,m,a.n,b.n,$time);
   for(m=0;m<a.n||m<b.n;m=m+1)if(m<60)$display("  %0d %h %h%0s",m,a.log[m],b.log[m],a.log[m]!==b.log[m]?" <-":"");
   $fatal(1);
  end
  if(verbose)$display("%0t operation %0d: %h",$time,ops,a.n>0?a.log[0]:0);
  if(verbose)$fflush;
  compared=compared+a.n;a.n=0;b.n=0;
 end endtask
 task wr(input [2:0] p,input [7:0] d);begin fork a.wr(p,d);b.wr(p,d);join end endtask
 task probe;begin fork a.probe;b.probe;join same;end endtask
 task sense;begin fork a.sense;b.sense;join same;end endtask
 task irq(input integer limit);begin fork a.wait_irq(limit);b.wait_irq(limit);join same;end endtask
 task dma(input [1:0] t,input integer c,input integer l);begin a.dma(t,c,l);b.dma(t,c,l);end endtask
 task cmd(input [71:0] bytes,input integer len,input integer mode);begin
  fork a.command(bytes,len,mode,0);b.command(bytes,len,mode,0);join same;
 end endtask
 task quiet(input integer t);repeat(t*TICK)@(negedge clk);endtask
 localparam integer MS=1000;
 // Reset by the operations register, the poll's interrupt and its four units.
 task soft_reset(input [7:0] dor);begin
  wr(2,dor&8'hfb);probe;wr(2,dor|8'h04);irq(4*MS*TICK);sense;sense;sense;sense;sense;probe;
 end endtask
 task seek(input [7:0] hu,input [7:0] cylinder);begin
  cmd({8'h0f,hu,cylinder},3,1);irq(100*MS*TICK);sense;probe;
 end endtask
 task recalibrate(input [7:0] hu);begin cmd({8'h07,hu},2,1);irq(100*MS*TICK);sense;probe;end endtask
 // READ, WRITE and the others: {code, hu, c, h, r, n, eot, gpl, dtl}.
 task transfer(input [7:0] code,input [7:0] hu,cy,h,s,z,eot,input integer bytes,input integer l);begin
  dma(code[4:0]==5'h05||code[4:0]==5'h09||code[4]?2'b10:2'b01,bytes,l);
  cmd({code,hu,cy,h,s,z,eot,8'h1b,8'hff},9,0);
 end endtask
 task format(input [7:0] code,input [7:0] hu,sc,d,input integer bytes);begin
  dma(2'b10,bytes,0);cmd({code,hu,8'h02,sc,8'h54,d},6,0);
 end endtask
 function automatic integer rnd(input integer m);begin rnd=$urandom(seed);seed=seed+7;rnd=((rnd>>3)&32'hfffffff)%m;end endfunction
 task boot(input [7:0] rate);begin
  probe;wr(7,rate);soft_reset(8'h1c);cmd(24'h03ff02,3,1);recalibrate(0);
 end endtask
 task report;$display("PASS part %0d tick %0d: %0d operations, %0d entries, longest time between requests %0d/%0d clocks",part,TICK,ops,compared,a.gap_max,b.gap_max);endtask
 // Another disk: the drive is empty for some clocks only.
 task swap(input integer n);begin @(negedge clk);present=0;repeat(n)@(negedge clk);present=1;end endtask
 task directed;begin
  // Without a disk, then with one: the change line until a step.
  probe;wr(2,'h0c);irq(4*MS*TICK);sense;sense;sense;sense;sense;probe;
  wr(2,'h1c);probe;wr(2,'h2d);probe;wr(2,'h1c);
  cmd(24'h03ff02,3,1);cmd(16'h0400,2,1);recalibrate(0);probe;
  transfer('he6,0,0,0,1,2,18,512,0);
  present=1;quiet(300);probe;recalibrate(0);probe;seek(0,1);probe;seek(0,1);seek(0,0);cmd(16'h0400,2,1);cmd(16'h0407,2,1);
  for(k=1;k<4;k=k+1)begin swap(k);quiet(300);probe;probe;seek(0,k);probe;end
  wr(7,0);
  // Every code: alone, only the ones that take no parameters or are invalid.
  for(i=0;i<256;i=i+1)begin
   j=i&31;
   if(!(j==6||j==12||(i&63)==5||(i&63)==9||(i&'h9f)==2||(i&'hbf)==10||(i&'hbf)==13||j==17||j==25||j==29||i==7||i==3||i==4||i==15))cmd(8'(i),1,1);
  end
  report;
 end endtask
 // Units and seeks.
 task seeks;begin
  present=1;quiet(300);boot(0);
  // Units, two at a time, a seek during a seek, an end not read.
  for(i=0;i<8;i=i+1)begin cmd({8'h04,8'(i)},2,1);recalibrate(8'(i));seek(8'(i),8'(i*5+3));end
  cmd(24'h0f0014,3,1);cmd(24'h0f0128,3,1);quiet(60*MS);cmd(8'h03,1,1);cmd(16'h0400,2,1);sense;sense;sense;
  cmd(24'h0f0200,3,1);cmd(8'h04,1,1);quiet(60*MS);sense;sense;
  cmd(24'h0f0200,3,1);wr(2,'h18);wr(2,'h1c);irq(4*MS*TICK);sense;sense;cmd(16'h0400,2,1);sense;
  recalibrate(0);seek(0,90);cmd(16'h0400,2,1);recalibrate(0);recalibrate(0);
  // TRACK 00 on the last of the 77 pulses, and one cylinder further.
  seek(0,77);recalibrate(0);seek(0,78);recalibrate(0);cmd(16'h0400,2,1);recalibrate(0);
  report;
 end endtask
 task reads;begin
  present=1;quiet(300);boot(0);
  // Reads and writes.
  transfer('he6,0,0,0,1,2,18,512,0);transfer('hc6,4,0,1,17,2,18,1024,3);transfer('hc6,0,0,0,18,2,18,1024,0);
  transfer('hc6,0,0,0,1,2,2,700,0);
  // Another disk just after a command.
  swap(1);quiet(300);probe;seek(0,1);probe;
  seek(0,2);transfer('h46,0,2,0,3,2,3,512,1);transfer('h45,0,2,0,3,2,18,512,1);transfer('h46,0,2,0,3,2,3,512,1);
  transfer('hc5,0,2,0,18,2,18,600,0);transfer('hc6,0,2,0,18,2,18,1024,0);transfer('h49,4,2,1,5,2,6,1024,0);
  dma(0,512,0);cmd(72'h4600020003020a1bff,9,0);
  // Other ID, sector, size, head, FM, rate; the end of the cylinder.
  transfer('h46,0,3,0,3,2,3,512,0);transfer('h46,0,2,1,3,2,3,512,0);transfer('h46,0,2,0,19,2,19,512,0);transfer('h46,0,2,0,0,2,19,512,0);
  transfer('h46,0,2,0,3,3,3,512,0);transfer('h06,0,2,0,3,2,3,512,0);wr(7,2);transfer('h46,0,2,0,3,2,3,512,0);cmd(16'h4a00,2,0);wr(7,3);cmd(16'h4a00,2,0);wr(7,0);
  transfer('h46,0,2,0,3,2,3,2000,0);transfer('hc6,4,2,1,18,2,18,2000,0);transfer('h45,1,2,0,3,2,3,512,0);
  cmd(16'h4a00,2,0);cmd(16'h4a04,2,0);cmd(16'h0a00,2,0);cmd(16'h4a01,2,0);
  report;
 end endtask
 task others;begin
  present=1;quiet(300);boot(0);seek(0,2);
  // Deleted, whole track, scan.
  transfer('h4c,0,2,0,3,2,4,1024,0);transfer('h6c,0,2,0,17,2,18,1024,0);transfer('hec,0,2,0,17,2,18,1024,0);
  transfer('h42,0,2,0,1,2,3,1536,0);transfer('h42,0,2,0,5,2,2,2000,0);transfer('h42,0,9,0,1,2,2,600,0);
  for(i=0;i<3;i=i+1)begin j=i==0?'h51:i==1?'h59:'h5d;transfer(8'(j),0,2,0,1,2,2,2000,0);transfer(8'(j),0,2,0,1,2,1,300,0);
   for(k=1;k<4;k=k+1)begin a.follow=k;b.follow=k;transfer(8'(j),0,2,0,1,2,1,2000,0);end a.follow=0;b.follow=0;
  end
  // Host too late; an error of the image; protected; no disk any more.
  transfer('h46,0,2,0,3,2,3,512,20);transfer('h45,0,2,0,3,2,3,512,20);
  bad=1;bad_address=((2*2)*18+3)*512+9;transfer('h46,0,2,0,3,2,5,1536,0);transfer('h42,0,2,0,1,2,5,2560,0);transfer('h45,0,2,0,3,2,5,1536,0);bad=0;
  writable=0;transfer('h45,0,2,0,3,2,3,512,0);format('h4d,0,2,'h55,8);cmd(16'h0400,2,1);writable=1;
  // FORMAT, and what it wrote. The IDs come from the pattern of the host: only
  // the first ones can be right.
  format('h4d,0,2,'h55,8);format('h4d,0,0,'h55,8);format('h4d,1,2,'h55,8);format('h0d,0,2,'h55,8);
  report;
 end endtask
 task modes;begin
  present=1;quiet(300);boot(0);seek(0,2);
  // Results of a seek end come before other commands.
  cmd(24'h0f0002,3,1);irq(100*MS*TICK);cmd(8'h46,1,1);sense;
  // Drives by the operations register, and the DMA gate.
  wr(2,'h1d);transfer('h46,0,2,0,3,2,3,512,0);cmd(16'h0400,2,1);wr(2,'h1c);
  wr(2,'h14);cmd(24'h0f0005,3,1);quiet(8*MS);probe;wr(2,'h1c);probe;sense;seek(0,2);
  // Resets in every phase.
  for(i=0;i<12;i=i+1)begin
   dma(2'b01,512,0);fork a.command(72'h4600020003020a1bff,9,2,3+i*37);b.command(72'h4600020003020a1bff,9,2,3+i*37);join same;sense;sense;sense;sense;sense;probe;
   cmd(24'h03ff02,3,1);
  end
  wr(5,'h46);wr(5,'h00);soft_reset('h1c);cmd(24'h03df02,3,1);
  report;
 end endtask
 // The non-DMA mode.
 task polled;begin
  present=1;quiet(300);boot(0);seek(0,2);
  cmd(24'h03ff03,3,1);a.latency=0;b.latency=0;
  cmd(72'h4600020003020a1bff,9,3);cmd(72'h450002000302041bff,9,3);cmd(72'h460002000302041bff,9,3);cmd(72'h590002000302041bff,9,3);cmd(24'h03ff02,3,1);report;
 end endtask
 task special;begin
  present=1;quiet(300);boot(0);
  // Special mode, back to PC AT mode, Base mode after a hardware reset.
  wr(2,'h88);probe;wr(2,'h8c);probe;irq(4*MS*TICK);sense;sense;sense;sense;recalibrate(1);recalibrate(0);transfer('h46,0,0,0,3,2,3,512,0);wr(2,'h08);probe;wr(2,'h1c);irq(4*MS*TICK);sense;sense;sense;sense;probe;
  fork a.stray(2'b01);b.stray(2'b01);join fork a.stray(2'b10);b.stray(2'b10);join fork a.stray(2'b00);b.stray(2'b00);join same;probe;
  // A 720 KB disk.
  m720=1;quiet(300);probe;seek(0,40);probe;wr(7,2);
  transfer('h46,0,40,0,3,2,3,512,0);transfer('hc6,0,40,0,9,2,9,1024,0);transfer('h45,4,40,1,9,2,9,512,0);transfer('h46,4,40,1,9,2,10,1024,0);
  wr(7,0);transfer('h46,0,40,0,3,2,3,512,0);wr(7,1);transfer('h46,0,40,0,3,2,3,512,0);cmd(16'h4a00,2,0);
  present=0;quiet(300);probe;seek(0,3);probe;
  @(negedge clk);reset=1;repeat(20)@(negedge clk);reset=0;repeat(200)@(negedge clk);probe;probe;irq(8*MS*TICK);sense;sense;sense;sense;sense;recalibrate(1);recalibrate(0);wr(2,'h0c);probe;
  // The first access as soon as the bus opens, then one that waits a little.
  @(negedge clk);reset=1;repeat(20)@(negedge clk);reset=0;
  fork a.rd(4);b.rd(4);join irq(8*MS*TICK);probe;sense;sense;sense;sense;seek(0,3);probe;
  @(negedge clk);reset=1;repeat(20)@(negedge clk);reset=0;fork a.rd(7);b.rd(7);join same;irq(8*MS*TICK);probe;
  // One read of 3F4h is the first access after the reset: Base mode by itself.
  @(negedge clk);reset=1;repeat(20)@(negedge clk);reset=0;repeat(2000)@(negedge clk);
  fork a.rd(4);b.rd(4);join irq(8*MS*TICK);probe;sense;sense;sense;sense;
  report;
 end endtask
 // An image that never answers: overrun after 2 s.
 task silent;begin
  present=1;quiet(300);boot(0);media_delay=6_000_000;a.limit=9_000_000;b.limit=9_000_000;transfer('h46,0,0,0,3,2,3,512,0);media_delay=20;
  quiet(600_000);transfer('h46,0,0,0,3,2,3,512,0);report;
 end endtask
 task random_step;reg [7:0] code,hu,cy,s,eot;integer z;begin
  code=8'(rnd(8)<<5);hu=8'(rnd(8)==0?rnd(8):rnd(2)*4);
  case(rnd(16))
   0:seek(hu,8'(rnd(6)?rnd(4):rnd(90)));
   1:recalibrate(hu);
   2:begin present=rnd(4)!=0;m720=1'(rnd(2));writable=rnd(4)!=0;quiet(300);probe;end
   3:wr(7,8'(m720?2:0));
   4:wr(7,8'(rnd(4)));
   5:begin soft_reset(8'h1c);cmd({8'h03,8'(8'hd0+rnd(3)*16),8'h02},3,1);end
   6:begin cmd({8'h04,hu},2,1);sense;end
   7:begin code=8'(rnd(256));if(code[4:0]==5'h08||code[4:0]==0)cmd(code,1,1);end
   8:begin cmd({code&8'h40|8'h0a,hu},2,0);end
   9:format(code&8'h40|8'h0d,hu,8'(rnd(4)),8'(rnd(256)),4+rnd(8));
   10:begin bad=1'(rnd(2));bad_address=21'(((a.m.dut.fdc.head_pos[0]*2+hu[2])*(m720?9:18)+rnd(5))*512+rnd(512));media_delay=1+rnd(200);end
   default:begin
    case(rnd(10))0,1,2,3:code=code|8'h06;4,5,6:code=(code&8'hc0)|8'h05;7:code=(code&8'hc0)|8'h09;8:code=code|8'h0c;
     default:case(rnd(4))0:code=(code&8'h60)|8'h02;1:code=code|8'h11;2:code=code|8'h19;default:code=code|8'h1d;endcase endcase
    if(rnd(8))code=code|8'h40;
    cy=rnd(12)?a.m.dut.fdc.head_pos[0]:8'(rnd(80));s=8'(1+rnd(m720?9:18));eot=rnd(2)?s:rnd(2)?(m720?9:18):8'(s+rnd(3));
    // Not a whole side of a disk: two sectors at most, if T/C comes.
    z=rnd(3)==0?1+rnd(1024):512*(1+rnd(2));if(code[4:0]==5'h02&&eot>4)eot=4;if(code[4:0]==5'h0c&&code[5]&&eot>s+1)eot=s+1;
    if(code[4]&&eot>s+2)eot=s+2;
    transfer(code,hu,cy,{7'b0,hu[2]^(rnd(12)==0)},s,rnd(16)?8'd2:8'd3,eot,z,rnd(6)==0?20:rnd(5));
   end
  endcase
  if(rnd(6)==0)probe;
 end endtask
 initial begin
  if(!$value$plusargs("seed=%d",seed))seed=1;
  if(!$value$plusargs("steps=%d",steps))steps=60;
  if(!$value$plusargs("part=%d",part))part=0;
  verbose=$test$plusargs("verbose");
  repeat(5)@(negedge clk);reset=0;repeat(200)@(negedge clk);
  if(part==0)directed;
  else if(part==3)seeks;
  else if(part==4)reads;
  else if(part==5)others;
  else if(part==6)modes;
  else if(part==7)silent;
  else if(part==8)polled;
  else if(part==9)special;
  else begin
   present=1;quiet(300);boot(0);
   if(part==2)begin
    storm=1;
    for(i=0;i<3;i=i+1)begin transfer('h46,0,0,0,1,2,18,1024,8);transfer('h45,0,0,0,3,2,18,1024,8);end
   end else for(step=1;step<=steps;step=step+1)random_step;
   report;
  end
  $finish;
 end
endmodule
