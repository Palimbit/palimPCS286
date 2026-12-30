// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The disc side of the CD-ROM card alone (pcs286_mister_cd_image) with a drive
// that leaves sec_rd_ready low: at every word of a sector in turn, at random,
// at the end of the sector and for longer than the queue holds. Every word
// must come once and in order, or the sector must end with an error. A reset
// of the drive in any part of a sector must not stop the next one. An answer of
// the host after the time limit must not reach a later sector, and a request whose
// image changes before it is served ends with an error. The model
// of hps_io sends a byte every fourth clock, its fastest. Simulation only.
`timescale 1ns/1ps
module mister_cd_waits_tb;
 reg clk=0,service=0;always #10.417 clk=!clk;initial begin #3;forever #8.889 service=!service;end
 reg [1:0] mounted=0,ack=0;reg [63:0] img_size=0;wire [31:0] lba;wire [5:0] more;wire [1:0] rd;reg [7:0] dout=0;reg wr=0;
 reg drive_reset=0,req=0,ready=0,done_ready=0;reg [19:0] at=0;
 wire present,change,raw,req_ready,valid,done,bad;wire [15:0] data;
 pcs286_mister_cd_image #(.HOST_TIMEOUT(20000)) disc(.clk_sys(service),.img_mounted(mounted),.img_size(img_size),
  .sd_lba(lba),.sd_blk_cnt(more),.sd_rd(rd),.sd_ack(ack),.sd_buff_dout(dout),.sd_buff_wr(wr),
`ifndef WITHOUT_DRIVE_RESET
  .drive_reset(drive_reset),
`endif
  .clk(clk),.media_present(present),.media_change(change),.media_raw(raw),.media_last_track(),.media_leadout(),.toc_addr(7'd0),.toc_data(),
  .sec_req_valid(req),.sec_req_ready(req_ready),.sec_req_lba(at),.sec_rd_valid(valid),.sec_rd_ready(ready),.sec_rd_data(data),
  .sec_done_valid(done),.sec_done_ready(done_ready),.sec_done_error(bad));
 task automatic fail(input string text);begin $display("FAIL %s",text);$fatal(1,"%s",text);end endtask

 string sheet="FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00:00\n";integer cut=0,stall=0;reg raw_sheet=0,mute=0;
 // Words that tell their place: the sector and the word within it.
 function automatic [15:0] word_at(input integer s,input integer w);word_at=16'(s*1217+w);endfunction
 function automatic [7:0] image(input integer unit,input integer n);integer size,s,w;reg [15:0] v;begin
  size=unit?2352:2048;s=n/size;w=(n%size)/2;v=word_at(s,w);image=n%2?v[15:8]:v[7:0];end endfunction
 initial begin:hps
  integer b,k,n,unit;
  forever begin
   @(posedge service);
   if(rd!=0&&!mute)begin
    unit=rd[1]?1:0;b=lba;repeat(5+$urandom_range(20)+stall)@(posedge service);stall=0;ack[unit]<=1;n=cut?cut:512*(more+1);cut=0;
    repeat(6)@(posedge service);
    for(k=0;k<n;k=k+1)begin
     dout<=!unit&&raw_sheet?(b*512+k<sheet.len()?sheet[b*512+k]:8'h0a):image(unit,b*512+k);
     wr<=1;@(posedge service);wr<=0;repeat(3)@(posedge service);
    end
    repeat(4)@(posedge service);ack<=0;repeat(4)@(posedge service);
   end
  end
 end
 task automatic mount(input integer unit,input integer size);begin
  @(posedge service);img_size<=64'(size);@(posedge service);mounted[unit]<=1;repeat(20)@(posedge service);mounted<=0;repeat(20)@(posedge service);
 end endtask

 // One sector. pause[w]: clocks of ready low once word w is there.
 integer pause[0:1175];integer done_wait=0,stop_at=-1,taken,errors;reg ended,error;reg [15:0] first_wrong;integer total=0;
 task automatic clear;integer i;begin for(i=0;i<1176;i=i+1)pause[i]=0;done_wait=0;stop_at=-1;end endtask
 task automatic sector(input integer n);integer words,w,k,t;begin
  words=raw?1176:1024;errors=0;taken=0;ended=0;error=0;
  @(negedge clk);req=1;at=20'(n);t=0;
  while(!req_ready)begin @(negedge clk);t=t+1;if(t>200000)fail("the next request is not taken");end
  @(negedge clk);req=0;
  for(w=0;w<words&&!ended;w=w+1)begin
   if(w==stop_at)begin drive_reset=1;@(negedge clk);drive_reset=0;ended=1;end
   else begin
    if(pause[w]!=0)begin
     ready=0;t=0;while(!valid&&!done)begin @(negedge clk);t=t+1;if(t>200000)fail("no word");end
     for(k=0;k<pause[w];k=k+1)@(negedge clk);
    end
    ready=1;t=0;
    while(!valid)begin @(negedge clk);t=t+1;if(t>200000||done)fail($sformatf("sector %0d: word %0d does not come",n,w));end
    if(data!==word_at(n,w))begin if(errors==0)first_wrong=16'(w);errors=errors+1;end
    taken=taken+1;@(negedge clk);ready=0;
   end
  end
  ready=0;
  if(!ended||stop_at<0)begin
   t=0;while(!done)begin @(negedge clk);t=t+1;if(valid)fail("a word too many");if(t>200000)fail("no end of the sector");end
   for(k=0;k<done_wait;k=k+1)begin @(negedge clk);if(!done)fail("the end of the sector does not wait");end
   if(stop_at==words)begin drive_reset=1;@(negedge clk);drive_reset=0;end
   else begin error=bad;done_ready=1;@(negedge clk);done_ready=0;end
  end
  total=total+1;
 end endtask
 task automatic good(input integer n,input string what);begin
  sector(n);if(errors!=0)fail($sformatf("%s: sector %0d, %0d words wrong, the first is %0d",what,n,errors,first_wrong));
  if(error)fail($sformatf("%s: sector %0d ends with an error",what,n));
 end endtask
 integer i,j,k,words;
 initial begin
  clear();repeat(20)@(posedge clk);
  for(k=0;k<2;k=k+1)begin
   if(k==0)mount(0,300*2048);
   else begin mount(1,300*2352);raw_sheet=1;mount(0,sheet.len());end
   i=0;while(!(present&&raw==k))begin @(negedge clk);i=i+1;if(i>200000)fail("no disc");end
   repeat(100)@(negedge clk);words=k?1176:1024;
   good(0,"no waits");
   // Each word waits once, for up to the time of twelve words.
   for(i=0;i<56;i=i+1)begin clear();for(j=i;j<words;j=j+56)pause[j]=1+$urandom_range(79);good(i,"a wait at each word");end
   for(i=0;i<8;i=i+1)begin clear();for(j=0;j<words;j=j+1)pause[j]=$urandom_range(3);good(100+i,"waits at random");end
   for(i=0;i<4;i=i+1)begin clear();done_wait=1+i*300;good(120+i,"a wait at the end");end
   // Too long for the queue: an error, and the next sector is right.
   for(i=0;i<6;i=i+1)begin
    clear();pause[i*150]=2000;sector(130+i);if(!error)fail($sformatf("a wait too long gives no error, %0d words wrong",errors));
    clear();good(140+i,"after a wait too long");
   end
   // A request that is cut short.
   clear();cut=700;sector(150);if(!error)fail("a short sector gives no error");good(151,"after a short sector");
   // A reset of the drive: at a word, in a wait, at the end.
   for(i=0;i<12;i=i+1)begin
    clear();stop_at=i==11 ? words:i*100;if(i[0]&&stop_at>0)pause[stop_at-1]=60;
    sector(160+i);clear();good(180+i,"after a reset of the drive");
   end
   // The host has read the request and answers after the limit: one and a half
   // times, and two and a half, where the sector behind gets no answer either.
   for(i=0;i<4;i=i+1)begin
    clear();stall=i[0]?50000:30000;sector(200+i);if(!error||taken!=words)fail("a late sector gives no error");
    if(stall==0)fail("the error waits for the host");
    if(i[0])begin clear();sector(210+i);if(!error)fail("no answer gives no error");end
    clear();good(220+i,"after a late answer");
   end
   // The image changes while its request waits.
   clear();mute=1;
   fork
    sector(230);
    begin while(rd==0)@(posedge service);repeat(50)@(posedge service);mount(k,k?300*2352:300*2048);if(rd!=0)fail("the request is not taken back");mute=0;end
   join
   if(!error)fail("a sector of the image taken out gives no error");
   repeat(400)@(negedge clk);i=0;while(!(present&&raw==k))begin @(negedge clk);i=i+1;if(i>200000)fail("no disc after the change");end
   repeat(100)@(negedge clk);clear();good(231,"after a change");
  end
  $display("PASS mister CD waits: %0d sectors",total);$finish;
 end
 initial begin #400000000;fail("watchdog");end
endmodule
