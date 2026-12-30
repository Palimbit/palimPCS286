// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). A reset in the middle of a disk command
// on the SiDi: the drive (pcs286_sidi_ata_rtc) on the storage module, with a
// model of the board's microcontroller on the SPI pins. For each phase, in
// clocks from the command to the reset, one command is started and cut by SRST
// (3F6h) at the end of an access, or by the reset of the machine at any clock.
// Then the drive must be as after a reset; a VERIFY, a write and a read of
// other sectors must end well with the right data, and the image may differ
// only in the sectors of the cut command, each of them all old or all new.
// +write, +sectors=<n>, +event=0 SRST, 1 SRST held, 2 machine reset, 3 the
// same with device 1 selected, interrupts off and SRST held before,
// +wait=<clocks between the polls of the microcontroller>,
// +atonce: a write is the first command after the reset, +kept: the sector to
// be read is still in the storage module, +step=, +first=,
// +last=. The last line counts the cuts by what the drive was doing.
// +measure: the length of the command, uncut. +port=<hex>: a single access to
// that port is cut by the reset of the machine instead of a disk command.
`timescale 1ns/1ps
module sidi_ata_reset_tb;
 localparam integer HELD=68;            // four tracks of 17 sectors
 reg clk=0;always #10 clk=!clk;reg reset=0;initial #1 reset=1;
 reg sck=1,mosi=0,su_n=1;wire miso,run,failed,dp,d40;
 wire bv,br,bw,blv,brv,brr,be;wire [31:0] bl;wire [7:0] bri,bli;wire [15:0] brd,bld;
 pcs286_sidi_storage #(.SLOW_ENGINE(2),.CDROM(1)) s(.clk(clk),.reset(reset),.slow_tick(1'b0),.sck(sck),.mosi(mosi),.ss_data_n(1'b1),.ss_osd_n(1'b1),.ss_user_n(su_n),.miso(miso),.run(run),.failed(failed),
  .load_ready(1'b1),.key_ready(1'b1),.floppy_valid(1'b0),.floppy_write(1'b0),.floppy_address(21'd0),.floppy_wdata(8'd0),.floppy_rsp_ready(1'b0),
  .disk_present(dp),.disk_40(d40),.block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),
  .block_read_index(bri),.block_read_data(brd),.block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),
  .block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be),.battery_busy(1'b0),.battery_changed(1'b0),.battery_index(6'd0),.battery_q(8'd0),.cd_hold(1'b0),.cd_reply(8'd0));
 reg board=0,iv=0,iw=0,ww=0,rr=0;reg [15:0] ip=0,id=0;wire ir,irv,irq14;wire [15:0] iq;wire [1:0] ie;
 pcs286_sidi_ata_rtc dut(.clk(clk),.reset(reset),.board_reset(board),.rtc_tick(1'b0),.io_valid(iv),.io_write(iw),.io_word(ww),.io_port(ip),.io_wdata(id),
  .io_ready(ir),.io_rsp_valid(irv),.io_rsp_ready(rr),.io_rdata(iq),.io_error(ie),
  .video_valid(),.video_write(),.video_word(),.video_port(),.video_wdata(),.video_ready(1'b1),.video_rsp_valid(1'b0),.video_rsp_ready(),.video_rdata(16'h1234),.video_error(2'd0),
  .battery_active(1'b0),.battery_address(1'b0),.battery_write(1'b0),.battery_data(8'd0),.battery_busy(),.battery_changed(),.battery_index(),.battery_q(),
  .irq8(),.nmi_mask(),.irq14(irq14),.media_present(dp),.model_40(d40),.media_writable(1'b1),
  .block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),.block_read_index(bri),.block_read_data(brd),
  .block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),.block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be));
 // ---- Microcontroller: polls, then moves the sector it was told of.
 reg [15:0] store[0:HELD*256-1];reg [7:0] in,sector[0:511];reg rd,wr;reg [31:0] lba;
 integer host_wait=200,outside=0,j,m;reg up=0,moving=0;
 task byte_(input [7:0] o);for(m=7;m>=0;m=m-1)begin sck=0;mosi=o[m];#21;in[m]=miso;sck=1;#21;end endtask
 task open;begin #100;su_n=0;#100;end endtask task close;begin #60;su_n=1;#300;end endtask
 task mount(input [7:0] n,input [31:0] size);begin open;byte_(8'h1d);for(j=0;j<8;j=j+1)byte_(j<4?size[8*j+:8]:8'h00);close;open;byte_(8'h1c);byte_(n);close;end endtask
 initial begin
  wait(up);mount(1,41820*512);open;byte_(8'h15);byte_(8'h06);close;
  forever begin
   repeat(host_wait)@(negedge clk);
   open;byte_(8'h16);byte_(0);{wr,rd}=in[1:0];byte_(0);for(j=3;j>=0;j=j-1)begin byte_(0);lba[8*j+:8]=in;end close;
   if(rd||wr)begin
    moving=1;if(lba>=HELD)outside=outside+1;
    // The card is read before the frame and written after it.
    for(j=0;j<512;j=j+1)sector[j]=lba>=HELD?8'h00:j&1?store[lba*256+j/2][15:8]:store[lba*256+j/2][7:0];
    open;byte_(rd?8'h17:8'h18);for(j=0;j<512;j=j+1)begin byte_(rd?sector[j]:8'h00);if(wr)sector[j]=in;end close;
    if(wr&&lba<HELD)for(j=0;j<256;j=j+1)store[lba*256+j]={sector[2*j+1],sector[2*j]};
    moving=0;
   end
  end
 end
 // ---- Guest. cut ends every loop, and with drop also the access under way.
 integer wrong=0,cases=0,phase=0;reg cut=0,drop=0,ended=0;reg [15:0] q;
 task bad(input string what,input integer v);begin wrong=wrong+1;if(wrong<=20)$display("  WRONG phase %0d: %s (%0h)",phase,what,v);end endtask
 task io(input w,word,input [15:0] port,data);integer t;begin
  @(negedge clk);t=0;
  if(!drop)begin iv=1;iw=w;ww=word;ip=port;id=data;#1;
   while(!ir&&!drop&&t<400000)begin @(negedge clk);#1;t=t+1;end
   if(t>=400000)begin bad("an access is never taken",port);$fatal(1,"FAIL SIDI ATA RESET: phase %0d",phase);end
   if(!drop)@(negedge clk);iv=0;
   t=0;while(!irv&&!drop&&t<400000)begin @(negedge clk);t=t+1;end
   if(t>=400000)begin bad("an access has no answer",port);$fatal(1,"FAIL SIDI ATA RESET: phase %0d",phase);end
   if(!drop)begin rr=1;q=iq;@(negedge clk);rr=0;end
   if(!drop)repeat(6)@(negedge clk);
  end
 end endtask
 task command(input [7:0] code,input integer at,n);begin
  io(1,0,16'h1f2,16'(n));io(1,0,16'h1f3,16'(at%17+1));io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0|16'(at/17));io(1,0,16'h1f7,16'(code));
 end endtask
 task settle(input drq,input string what);integer t;begin
  t=0;do begin io(0,0,16'h3f6,0);t=t+1;end while(q[7]&&t<200000&&!cut);
  if(!cut)begin if(t>=200000)begin bad({what,": BSY never clears"},q);$fatal(1,"FAIL SIDI ATA RESET: phase %0d",phase);end if(q[7:0]!==(drq?8'h58:8'h50))bad({what,": status"},q);end
 end endtask
 function [15:0] value(input integer g,at,k);value=16'(g*16'h4d31+at*16'h0107+k*3);endfunction
 task transfer(input w,input integer at,n,g,input string what);integer z,k;begin
  command(w?8'h30:8'h20,at,n);
  for(z=0;z<n&&!cut;z=z+1)begin
   settle(1,what);
   for(k=0;k<256&&!cut;k=k+1)begin
    io(w,1,16'h1f0,value(g,at+z,k));
    if(!w&&!cut&&q!==store[(at+z)*256+k])begin if(k==0||k==255)bad({what,": data"},q);end
   end
  end
  if(!cut)settle(0,what);
  if(!cut)ended=1;
 end endtask
 integer event_number=0,sectors=1,first=0,last=3000,step=7,i,k,generation=1,news,olds,longest=0;reg writing=0;
 localparam integer CUT=17,OTHER=40,READ=51;
 reg [15:0] old_data[0:HELD*256-1];reg atonce=0,kept=0;reg [15:0] port;
 // Cuts by the state of the drive: the program of the command, a sector asked
 // for, waited for, on the SPI pins, data to and from the guest, all over.
 integer c_run=0,c_ask=0,c_wait=0,c_move=0,c_out=0,c_in=0,c_end=0;
 task count_cut;begin
  if(ended)c_end=c_end+1;
  else case(dut.disk.state)
   3'd2:c_ask=c_ask+1;3'd3:if(moving)c_move=c_move+1;else c_wait=c_wait+1;
   3'd4:c_out=c_out+1;3'd5:c_in=c_in+1;default:c_run=c_run+1;
  endcase
 end endtask
 // One access, cut; the next ones must be answered, and a register of the
 // clock's memory is as before or as written.
 task single;integer t;reg [7:0] v;begin
  for(phase=first;phase<=last;phase=phase+1)for(k=0;k<2;k=k+1)begin
   cases=cases+1;v=8'(phase*7+k+1);
   io(1,0,16'h0070,16'h0020);io(1,0,16'h0071,16'h0055);io(1,0,16'h0070,16'h0020);
   @(negedge clk);iv=1;iw=k[0];ww=0;ip=port;id=16'(v);#1;t=0;
   while(t<phase)begin
    @(posedge clk);if(iv&&ir)begin #1;iv=0;end if(irv)c_out=c_out+1;t=t+1;
   end
   #2;if(ended)c_end=c_end+1;board=1;iv=0;repeat(4+phase%7)@(negedge clk);board=0;repeat(3)@(negedge clk);
   io(0,0,16'h03f6,0);if(q[7:0]!==8'h50)bad("status after a cut access",q);
   io(1,0,16'h0070,16'h0020);io(0,0,16'h0071,0);
   if(q[7:0]!==8'h55&&!(port==16'h0071&&k==1&&q[7:0]===v))bad("the clock's memory",q);
  end
 end endtask
 initial begin
  if($value$plusargs("event=%d",i))event_number=i;if($value$plusargs("sectors=%d",i))sectors=i;if($value$plusargs("wait=%d",i))host_wait=i;
  if($value$plusargs("first=%d",i))first=i;if($value$plusargs("last=%d",i))last=i;if($value$plusargs("step=%d",i))step=i;
  writing=$test$plusargs("write")!=0;atonce=$test$plusargs("atonce")!=0;kept=$test$plusargs("kept")!=0;
  for(i=0;i<HELD;i=i+1)for(k=0;k<256;k=k+1)store[i*256+k]=value(0,i,k);
  repeat(20)@(negedge clk);reset=0;force s.bios_ready=1'b1;up=1;wait(dp&&run);repeat(400)@(negedge clk);settle(0,"start");
  if($test$plusargs("measure"))begin
   fork
    transfer(writing,CUT,sectors,1,"uncut command");
    begin while(!(iv&&ir&&iw&&ip==16'h1f7))@(posedge clk);i=0;while(!ended)begin @(posedge clk);i=i+1;end end
   join
   if(wrong!=0)$fatal(1,"FAIL SIDI ATA RESET: uncut command");
   $display("LENGTH %0d",i);$finish;
  end
  if($value$plusargs("port=%h",port))begin
   single;if(wrong!=0)$fatal(1,"FAIL SIDI ATA RESET: port %h",port);
   $display("PASS SIDI ATA RESET: port %h: %0d phases, with an answer waiting in %0d",port,cases,c_out);$finish;
  end
  for(phase=first;phase<=last;phase=phase+step)begin
   cases=cases+1;generation=generation+2;
   for(i=0;i<HELD*256;i=i+1)old_data[i]=store[i];
   cut=0;drop=0;ended=0;
   if(event_number==3)begin io(1,0,16'h3f6,16'h0002);end
   fork
    transfer(writing,CUT,sectors,generation,"cut command");
    begin
     // From the clock the drive takes the command.
     while(!(iv&&ir&&iw&&ip==16'h1f7))@(posedge clk);
     repeat(phase)@(posedge clk);count_cut;cut=1;
     if(event_number==2)begin #2;drop=1;board=1;iv=0;rr=0;end
    end
   join
   if(event_number==3)begin io(1,0,16'h1f6,16'h00b0);io(1,0,16'h3f6,16'h0006);@(negedge clk);drop=1;board=1;end
   if(event_number>=2)begin repeat(phase%5==0?3000:4+phase%40)@(negedge clk);board=0;drop=0;repeat(3)@(negedge clk);end
   else begin
    io(1,0,16'h3f6,16'h0004);if(event_number==1)repeat(3000)@(negedge clk);
    io(1,0,16'h3f6,16'h0000);
   end
   cut=0;settle(0,"after the reset");
   if(irq14)bad("IRQ14 after the reset",0);
   // The command block of a reset drive: Error, count, number 01h, cylinder 0.
   io(0,0,16'h1f1,0);if(q[7:0]!==8'h01)bad("Error after the reset",q);
   io(0,0,16'h1f6,0);if(q[4])bad("device 1 after the reset",q);
   // The write at once fills the drive's buffer, which a sector still on its
   // way must not be read from.
   if(atonce)transfer(1,OTHER,2,generation+1,"write at once");
   command(8'h40,READ,1);settle(0,"VERIFY");if(!irq14)bad("no IRQ14 after VERIFY",0);
   if(!atonce)transfer(1,OTHER,2,generation+1,"next write");transfer(0,CUT,1,0,"read of the cut sector");
   // The storage module keeps the last sector read: with this one the next
   // command that is cut has to fetch its own from the microcontroller.
   if(!kept)transfer(0,READ,1,0,"next read");
   i=0;while((moving||s.pending||s.state!=0)&&i<200000)begin @(negedge clk);i=i+1;end if(i>=200000)bad("the storage module never rests",s.state);
   repeat(200)@(negedge clk);
   if(failed)bad("the storage module has failed",0);
   if(outside!=0)bad("a sector outside",outside);
   for(i=0;i<HELD;i=i+1)begin
    news=0;olds=0;
    for(k=0;k<256;k=k+1)begin
     if(i==OTHER||i==OTHER+1)begin if(store[i*256+k]===value(generation+1,i,k))news=news+1;end
     else begin
      if(store[i*256+k]===old_data[i*256+k])olds=olds+1;
      if(writing&&i>=CUT&&i<CUT+sectors&&store[i*256+k]===value(generation,i,k))news=news+1;
     end
    end
    if(olds!=256&&news!=256)bad("sector of the image",i);
   end
  end
  if(wrong!=0)$fatal(1,"FAIL SIDI ATA RESET: %0d wrong in %0d phases",wrong,cases);
  $display("CUTS run %0d ask %0d wait %0d move %0d out %0d in %0d end %0d",c_run,c_ask,c_wait,c_move,c_out,c_in,c_end);
  $display("PASS SIDI ATA RESET: event %0d, %s %0d sectors, wait %0d: %0d phases, %0d to %0d clocks after the command",event_number,writing?"write":"read",sectors,host_wait,cases,first,last);
  $finish;
 end
endmodule
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);assign outclk=inclk[0];endmodule
