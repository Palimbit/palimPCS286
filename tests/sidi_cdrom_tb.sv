// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The ATAPI CD-ROM of the SiDi build (pcs286_sidi_cdrom behind
// pcs286_sidi_storage and its SPI block) between a host and a model of the
// board's microcontroller.
// The microcontroller's side is a state machine of its own on the SPI pins,
// in the order of its firmware's IDE service: poll, read the command block,
// answer IDENTIFY PACKET DEVICE and PACKET with a unit that has or has not a
// disc (TEST UNIT READY, REQUEST SENSE, INQUIRY, READ CAPACITY, READ TOC,
// READ(10), MODE SENSE, MODE SELECT(10), anything else an error). It waits
// for bit 2 of the status before every block, as the firmware does, and
// counts every block it writes while the host has not read the one before.
// The host's side issues the register sequences of ATA/ATAPI-4 (9.3, 9.4,
// 9.11, 9.16.1) and compares registers, interrupt line and data.
// SPI: 24 MHz against the 48 MHz clk, mode 3.
// +resets=<0 SRST, 1 DEVICE RESET, 2 the machine's reset>, +first=, +last=,
// +step=: in place of the rest, a READ(10) of two sectors is cut that many
// clocks after its PACKET command, SRST and DEVICE RESET at the end of an
// access and the machine's reset at any clock. The device must be as after a
// reset, and the next commands must give their own data. The line CUTS counts
// the cuts by what the device was doing, +measure gives the length of the
// command, uncut, and +pause=<ns> makes the microcontroller wait before
// every poll.
`timescale 1ns/1ps
module sidi_cdrom_tb #(parameter integer BYTES=2048);
 reg clk=0;always #10.417 clk=!clk;
 reg power=1,reset=1;
 reg sck=1,mosi=0,sd_n=1,su_n=1;wire miso;
 reg lr=1;wire lv;
 wire cd_valid,cd_sof,cd_clock,cd_reset,cd_enable,cd_first;wire [7:0] cd_data,cd_byte,cd_command,cd_reply;wire [10:0] cd_count;
 wire storage_failed;
 pcs286_sidi_storage #(.SLOW_ENGINE(2),.CDROM(1)) storage(.clk(clk),.reset(power),.slow_tick(1'b0),.sck(sck),.mosi(mosi),.ss_data_n(sd_n),.ss_osd_n(1'b1),.ss_user_n(su_n),.miso(miso),
  .run(),.ram_mib(),.volume(),.flush(),.failed(storage_failed),.load_valid(lv),.load_ready(lr),.load_word(),.load_data(),
  .sound_write(),.sound_address(),.sound_data(),.sound_valid(),
  .osd_write(),.osd_address(),.osd_data(),.osd_enabled(),.key_valid(),.key_ready(1'b1),.key_data(),.mouse_event(),.mouse_buttons(),.mouse_dx(),.mouse_dy(),
  .floppy_present(),.floppy_720(),.floppy_writable(),.floppy_valid(1'b0),.floppy_write(1'b0),.floppy_ready(),.floppy_address(21'd0),.floppy_wdata(8'd0),
  .floppy_rsp_valid(),.floppy_rsp_ready(1'b1),.floppy_rdata(),.floppy_error(),
  .disk_present(),.disk_40(),.disk_writable(),.block_valid(1'b0),.block_ready(),.block_write(1'b0),.block_lba(32'd0),.block_read_index(),.block_read_data(16'd0),
  .block_load_valid(),.block_load_index(),.block_load_data(),.block_rsp_valid(),.block_rsp_ready(1'b1),.block_error(),
  .battery_active(),.battery_address(),.battery_write(),.battery_data(),.battery_busy(1'b0),.battery_changed(1'b0),.battery_index(6'd0),.battery_q(8'd0),
  .cd_hold(1'b0),.cd_valid(cd_valid),.cd_sof(cd_sof),.cd_data(cd_data),.cd_clock(cd_clock),.cd_reset(cd_reset),.cd_enable(cd_enable),.cd_first(cd_first),
  .cd_byte(cd_byte),.cd_command(cd_command),.cd_count(cd_count),.cd_reply(cd_reply));
 reg iv=0,iw=0;reg [15:0] ip=0,id=0;wire ir,irv,irq;wire [15:0] iq;wire [1:0] ie;
 wire next_valid,next_rsp_ready;reg next_rsp_valid=0;reg [15:0] next_port=0,next_data=0;reg next_write=0;integer next_count=0,next_card=0;reg fitted=1;
 wire audio;reg room=0,cut=0,drop=0;
 pcs286_sidi_cdrom #(.BUFFER_BYTES(BYTES)) dut(.clk(clk),.power_on(power),.reset(reset),.fitted(fitted),.io_valid(iv),.io_write(iw),.io_port(ip),.io_wdata(id),
  .io_ready(ir),.io_rsp_valid(irv),.io_rsp_ready(!drop),.io_rdata(iq),.io_error(ie),
  .next_valid(next_valid),.next_ready(!next_rsp_valid),.next_rsp_valid(next_rsp_valid),.next_rsp_ready(next_rsp_ready),
  .next_rdata({8'h5a,next_port[7:0]+8'd1}),.next_error(2'd2),.irq(irq),
  .fw_valid(cd_valid),.fw_sof(cd_sof),.fw_data(cd_data),.sck(cd_clock),.sck_reset(cd_reset),.sck_enable(cd_enable),.sck_first(cd_first),
  .sck_byte(cd_byte),.sck_command(cd_command),.sck_count(cd_count),.sck_reply(cd_reply),.audio(audio),.audio_room(room));
 // The next device of the channel answers every port with 5Ah and its low
 // byte + 1, and error 2.
 always @(posedge clk)begin
  if(next_valid&&!next_rsp_valid)begin next_rsp_valid<=1;next_port<=ip;next_data<=id;next_write<=iw;next_count<=next_count+1;
   if(ip[15:3]==13'h002e||ip==16'h0376)next_card<=next_card+1;end
  else if(next_rsp_valid&&next_rsp_ready)next_rsp_valid<=0;
 end
 integer irqs=0;reg irq_q=0;always @(posedge clk)begin irq_q<=irq;if(irq&&!irq_q)irqs<=irqs+1;end
 integer errors=0;
 // The run ends at the first failure, unless +all is given.
 always @(errors)if(errors!=0&&!$test$plusargs("all"))begin #1;$display("FAIL: stopped at the first failure");$finish;end
 task bad(input [8*60-1:0] what);begin $display("FAIL %0s (%0t)",what,$time);errors=errors+1;if(errors>20)$fatal(1);end endtask

 // ---- The microcontroller.
 localparam real H=21;
 reg [7:0] in;integer k;
 reg disc=0;reg [7:0] key=0,asc=0,ascq=0;
 reg [7:0] sbuf[0:2351],cdb[0:11],tfr[0:7],parameters[0:63];
 reg [7:0] sent[0:16383];integer sent_n=0,parameter_n=0;
 integer commands=0,leaked=0,nops=0,blocks=0,overwritten=0,limit_seen=0,polls=0,stale=0,timeouts=0,frames=0;
 reg outstanding=0,given_up=0,stall=0,cs1=0;
 reg trace=0;initial trace=$test$plusargs("trace");
 reg [7:0] types=0;reg [31:0] features=0;reg [8*200-1:0] text=0;
 function [7:0] sector_byte(input [31:0] lba,input integer i);sector_byte=8'(lba*7+i*3+(i>>8)*5+1);endfunction
 function [7:0] identify_byte(input integer i);
  identify_byte=i==0?8'h80:i==1?8'h85:i==98?8'h00:i==99?8'h01:i==252?8'hfe:i==253?8'hff:8'(i*11+3);endfunction
 task spi(input [7:0] o);begin for(k=7;k>=0;k=k-1)begin sck=0;mosi=o[k];#H;in[k]=miso;sck=1;#H;end end endtask
 task on(input user);begin #150;if(user)su_n=0;else sd_n=0;#100;frames=frames+1;end endtask
 task off;begin #60;su_n=1;sd_n=1;#300;end endtask
 reg [7:0] st;integer j,n;
 integer pause=0;
 task get_status;begin if(pause!=0)#(pause);on(0);spi(0);st=in;repeat(5)spi(0);off;polls=polls+1;end endtask
 task write_task_file(input [7:0] e,c,s,l,h,d);begin
  on(0);spi(8'h90);repeat(8)spi(0);spi(e);spi(0);spi(c);spi(0);spi(s);spi(0);spi(l);spi(0);spi(h);spi(0);spi(d);off;end endtask
 task write_status(input [7:0] s);begin on(0);spi(8'hf0);spi(s);repeat(4)spi(0);off;end endtask
 task send_error;begin write_task_file({key[3:0],4'h4},8'h03,0,0,0,8'ha0);write_status(8'h91);end endtask
 task sense(input [7:0] a,b,c);begin key=a;asc=b;ascq=c;end endtask
 // A block for the host: wait until the one before is read.
 integer left,at,bytes,waited;
 task write_packet(input integer size,input [15:0] limit,input last);begin
  left=size;at=0;
  begin:blocks_
   forever begin
    bytes=left<limit?left:limit;
    waited=0;get_status;
    while(!st[2])begin #2000;get_status;waited=waited+1;if(waited>20000)begin bad("the microcontroller waits for ever");$fatal(1);end end
    if(outstanding&&!given_up)overwritten=overwritten+1;
    write_task_file(0,8'h02,0,bytes[7:0],bytes[15:8],8'ha0);
    if(stall&&at!=0)hold_queue;
    if(bytes!=0)begin
     on(0);spi(8'ha0);repeat(5)spi(0);
     for(j=0;j<bytes;j=j+1)begin spi(sbuf[at+j]);if(!given_up)begin sent[sent_n]=sbuf[at+j];sent_n=sent_n+1;end end
     off;outstanding=1;blocks=blocks+1;
     // The status must not tell of the block before any more.
     if(stall&&at!=0)begin get_status;if(st[2])stale=stale+1;lr=1;#3000;on(0);spi(8'h53);spi(8'h00);off;end
    end
    at=at+bytes;left=left-bytes;
    write_status(last&&left==0?8'h90:8'h10);
    if(left==0)disable blocks_;
   end
  end
 end endtask
 integer lba,len,size;
 task packet(input [15:0] host_limit);reg [15:0] limit;begin
  limit=host_limit;
  if(limit==0||limit>BYTES)limit_seen=limit_seen+1;
  if(limit==0||limit==16'hffff)limit=16'hfffe;
  write_task_file(0,8'h01,tfr[3],tfr[4],tfr[5],tfr[6]);write_status(8'h24);
  waited=0;get_status;
  while(!st[3]&&waited<400)begin #50000;get_status;waited=waited+1+pause/50000;end
  if(!st[3])begin timeouts=timeouts+1;if(trace)$display("%0t no packet",$time);sense(2,4,0);send_error;end
  else begin
   on(0);spi(8'hb0);repeat(5)spi(0);for(j=0;j<12;j=j+1)begin spi(8'hff);cdb[j]=in;end off;
   if(trace)$display("%0t packet %h %h %h %h %h %h %h %h %h, limit %h",$time,cdb[0],cdb[1],cdb[2],cdb[3],cdb[4],cdb[5],cdb[6],cdb[7],cdb[8],limit);
   case(cdb[0])
    8'h00:if(disc)begin sense(0,0,0);write_task_file(0,8'h03,0,0,0,8'ha0);write_status(8'h90);end else begin sense(2,8'h3a,0);send_error;end
    8'h03:begin
     size=cdb[4]?cdb[4]:4;if(size>16)size=16;
     for(j=0;j<16;j=j+1)sbuf[j]=j==0?8'hf0:j==2?key:j==12?asc:j==13?ascq:8'h00;
     write_status(8'h28);write_packet(size,limit,1);
    end
    8'h12:begin
     size={cdb[3],cdb[4]};if(size>36)size=36;
     for(j=0;j<36;j=j+1)sbuf[j]=j==0?8'h05:j==1?8'h80:j==2||j==3?8'h02:j>=8&&j<32?8'(8'h41+j):8'h00;
     sense(0,0,0);write_status(8'h28);write_packet(size,limit,1);
    end
    8'h25:if(!disc)begin sense(2,8'h3a,0);send_error;end else begin
     for(j=0;j<8;j=j+1)sbuf[j]=j==2?8'h4e:j==3?8'h1f:j==6?8'h08:8'h00;
     sense(0,0,0);write_status(8'h28);write_packet(8,limit,1);
    end
    8'h43:if(!disc)begin sense(2,8'h3a,0);send_error;end else begin
     size={cdb[7],cdb[8]};if(size>20)size=20;
     for(j=0;j<20;j=j+1)sbuf[j]=j==1?8'h12:j==2||j==3||j==6?8'h01:j==5||j==13?8'h14:j==14?8'haa:j==18?8'h4e:j==19?8'h20:8'h00;
     sense(0,0,0);write_status(8'h28);write_packet(size,limit,1);
    end
    8'h28:if(!disc)begin sense(2,8'h3a,0);send_error;end else begin
     lba={cdb[2],cdb[3],cdb[4],cdb[5]};len={cdb[7],cdb[8]};
     sense(0,0,0);write_status(8'h28);
     while(len!=0)begin
      len=len-1;for(j=0;j<2048;j=j+1)sbuf[j]=sector_byte(lba,j);
      lba=lba+1;write_packet(2048,limit,len==0);
     end
    end
    8'h55:begin
     size={cdb[7],cdb[8]};if(size>limit)size=limit;
     write_task_file(0,0,0,size[7:0],size[15:8],8'ha0);write_status(8'h34);
     waited=0;get_status;
     while(!st[3]&&waited<2000)begin #50000;get_status;waited=waited+1;end
     if(!st[3])begin timeouts=timeouts+1;sense(2,4,0);send_error;end
     else begin
      on(0);spi(8'hb0);repeat(5)spi(0);for(j=0;j<size;j=j+1)begin spi(8'hff);parameters[j]=in;end off;parameter_n=size;
      if(size<8)begin sense(5,8'h1a,0);send_error;end
      else begin sense(0,0,0);write_task_file(0,8'h03,0,0,0,8'ha0);write_status(8'h90);end
     end
    end
    8'h1a,8'h5a:begin sense(5,8'h20,0);send_error;end
    default:begin sense(5,8'h3a,0);send_error;end
   endcase
  end
 end endtask
 task serve;begin
  get_status;
  if(st[2])begin
   on(0);spi(8'h80);repeat(5)spi(0);
   for(n=0;n<8;n=n+1)begin spi(0);if(n==6)cs1=in[0];spi(0);tfr[n]=in;end
   off;
   commands=commands+1;
   if(trace)$display("%0t command %h, blocks %0d",$time,tfr[7],blocks);
   if(!cs1||tfr[6][4])begin leaked=leaked+1;write_status(8'h91);end
   else case(tfr[7])
    8'ha1:begin
     write_task_file(0,tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);write_status(8'h08);
     on(0);spi(8'ha0);repeat(5)spi(0);for(j=0;j<512;j=j+1)spi(identify_byte(j));off;outstanding=1;blocks=blocks+1;
     write_status(8'h90);
    end
    8'ha0:packet({tfr[5],tfr[4]});
    8'h00:begin nops=nops+1;write_task_file(tfr[1],tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);write_status(8'h90);end
    default:begin leaked=leaked+1;write_task_file(8'h04,tfr[2],tfr[3],tfr[4],tfr[5],tfr[6]);write_status(8'h91);end
   endcase
  end
  // What it wrote for a command given up was dropped.
  if(given_up)outstanding=0;
  given_up=0;
 end endtask
 // A file frame whose third byte the memory does not take holds every byte
 // after it in the receive queue.
 task hold_queue;begin
  lr=0;on(0);spi(8'h55);spi(0);off;on(0);spi(8'h53);spi(8'hff);off;on(0);spi(8'h54);spi(8'h11);spi(8'h22);spi(8'h33);off;#500;end endtask
 reg serving=0,hold_end=0;
 initial begin
  @(negedge power);#2000;
  // Start-up: core type, menu text, features.
  on(1);spi(8'hff);types=in;off;
  on(1);spi(8'h14);for(j=0;j<200;j=j+1)begin spi(0);text[8*(199-j)+:8]=in;end off;
  on(1);spi(8'h80);spi(0);if(in==8'h80)for(j=0;j<4;j=j+1)begin spi(0);features={features[23:0],in};end off;
  on(0);spi(8'hfa);spi(8'h04);off;
  serving=1;
  forever begin
   if(hold_end)begin
    // The end of a command while the queue is held: the poll after it must
    // read no command.
    get_status;
    if(st[2])begin
     on(0);spi(8'h80);repeat(5)spi(0);for(n=0;n<8;n=n+1)begin spi(0);spi(0);tfr[n]=in;end off;commands=commands+1;
     write_task_file(0,8'h01,tfr[3],tfr[4],tfr[5],tfr[6]);write_status(8'h24);
     get_status;while(!st[3])begin #20000;get_status;end
     on(0);spi(8'hb0);repeat(5)spi(0);for(j=0;j<12;j=j+1)begin spi(8'hff);cdb[j]=in;end off;
     hold_queue;
     write_status(8'h90);
     get_status;if(st[2])stale=stale+1;
     lr=1;#3000;hold_end=0;
     on(0);spi(8'h53);spi(8'h00);off;
    end
   end else serve;
   #20000;
  end
 end

 // ---- The host.
 reg [15:0] r;integer t;
 task io(input w,input [15:0] p,input [15:0] d);begin
  @(negedge clk);iv=1;iw=w;ip=p;id=d;
  while(!ir&&!drop)@(negedge clk);
  if(!drop)@(negedge clk);
  iv=0;
  while(!irv&&!drop)@(negedge clk);
  if(!drop)begin r=iq;@(negedge clk);end
 end endtask
 task wr(input [15:0] p,input [7:0] d);io(1,p,{8'h00,d});endtask
 task rd(input [15:0] p);io(0,p,0);endtask
 task expect_(input [15:0] p,input [7:0] want,input [8*60-1:0] what);begin
  rd(p);if(r[7:0]!==want)begin $display("FAIL %0s: port %h reads %h, not %h (%0t)",what,p,r[7:0],want,$time);errors=errors+1;end end endtask
 task signature(input [7:0] dev,input [8*60-1:0] what);begin
  expect_(16'h172,8'h01,what);expect_(16'h173,8'h01,what);expect_(16'h174,8'h14,what);expect_(16'h175,8'heb,what);expect_(16'h176,dev,what);end endtask
 task wait_ready(input [8*60-1:0] what);begin
  t=0;rd(16'h376);while(r[7]&&t<3000000)begin repeat(20)@(negedge clk);rd(16'h376);t=t+1;end
  if(r[7])begin bad(what);$fatal(1);end end endtask
 task wait_irq(input [8*60-1:0] what);begin
  t=0;while(!irq&&t<60000000)begin @(negedge clk);t=t+1;end
  if(!irq)begin bad(what);$fatal(1);end end endtask
 reg [7:0] got[0:16383];integer got_n=0,block_n=0,first_block=0,last_block=0,irqs0;
 reg [7:0] status_end,error_end;
 reg slow=0,stray=0;integer strays=0;
 // PACKET: the command packet, then every block until the end.
 // polled: nIEN is set and the host reads Alternate Status instead.
 task packet_command(input [95:0] c,input [15:0] limit,input polled,input [8*60-1:0] what);integer i,count,words;begin
  got_n=0;block_n=0;first_block=0;last_block=0;sent_n=0;irqs0=irqs;
  wr(16'h171,0);wr(16'h174,limit[7:0]);wr(16'h175,limit[15:8]);wr(16'h177,8'ha0);
  wait_ready(what);
  // DRDY from the first answer after a reset on.
  if((r&8'hc9)!=8'h48)bad(what);
  expect_(16'h172,8'h01,what);
  if(irq||irqs!=irqs0)bad("interrupt for the command packet");
  for(i=0;i<6;i=i+1)begin
   if(slow)repeat(3000)@(negedge clk);
   rd(16'h376);if(!r[3]||r[7])bad("DRQ falls before the end of the command packet");
   io(1,16'h170,{c[95-16*i-8-:8],c[95-16*i-:8]});
  end
  rd(16'h376);if(r[3])bad("DRQ after the command packet");
  begin:steps
   forever begin
    // Reads of the data port while BSY is set and no block is there.
    if(stray)for(i=0;i<100;i=i+1)begin rd(16'h376);if(r[7])begin io(0,16'h170,0);strays=strays+1;end repeat(80)@(negedge clk);end
    if(polled)begin repeat(40)@(negedge clk);wait_ready(what);if(irq)bad("interrupt with nIEN");rd(16'h376);end
    else begin wait_irq(what);rd(16'h376);@(negedge clk);if(!irq)bad("Alternate Status took the interrupt");end
    rd(16'h177);status_end=r[7:0];
    @(negedge clk);if(irq)bad("interrupt after Status");
    if(!status_end[3])disable steps;
    expect_(16'h172,8'h02,what);
    rd(16'h174);count=r[7:0];rd(16'h175);count=count|r[7:0]<<8;
    if(count==0||count>BYTES||(limit!=0&&limit!=16'hffff&&count>limit))begin $display("FAIL %0s: block of %0d bytes",what,count);errors=errors+1;end
    if(block_n==0)first_block=count;
    last_block=count;block_n=block_n+1;
    words=(count+1)/2;
    if(stray)repeat(3)io(1,16'h170,16'hdead);
    for(i=0;i<words;i=i+1)begin
     if(i==words-1)begin rd(16'h376);if(!r[3])bad("DRQ falls before the last word");end
     io(0,16'h170,0);got[got_n]=r[7:0];got_n=got_n+1;
     if(2*i+1<count)begin got[got_n]=r[15:8];got_n=got_n+1;end
    end
    outstanding=0;
    rd(16'h376);if(r[3])bad("DRQ after the last word");
   end
  end
  rd(16'h171);error_end=r[7:0];
  expect_(16'h172,8'h03,what);
  if(status_end[7])bad(what);
 end endtask
 task same_as_sent(input [8*60-1:0] what);integer i,d;begin
  d=got_n!=sent_n;for(i=0;i<got_n&&i<sent_n;i=i+1)if(got[i]!==sent[i])d=d+1;
  if(d!=0||got_n==0)begin $display("FAIL %0s: %0d bytes, %0d sent, different %0d",what,got_n,sent_n,d);errors=errors+1;end end endtask
 task sectors(input [31:0] first,input integer many,input [8*60-1:0] what);integer i,d;begin
  d=got_n!=many*2048;for(i=0;i<got_n;i=i+1)if(got[i]!==sector_byte(first+i/2048,i%2048))d=d+1;
  if(d!=0)begin $display("FAIL %0s: %0d bytes, different %0d",what,got_n,d);errors=errors+1;end end endtask
 task ends(input [7:0] status,input [7:0] error,input integer more,input [8*60-1:0] what);begin
  if(status_end!==status||(status[0]&&error_end!==error)||irqs!=irqs0+more)begin
   $display("FAIL %0s: status %h error %h, interrupts %0d",what,status_end,error_end,irqs-irqs0);errors=errors+1;end end endtask
 function [95:0] read10(input [31:0] l,input [15:0] many);read10={8'h28,8'h00,l,8'h00,many,24'h0};endfunction
 integer i,seen,total_blocks;reg found;
 // The command that is cut: every loop ends with cut, every access with drop.
 // stage: 0 the packet, 1 a wait for a sector, 2 a sector to the host, 3 the
 // end of the command, 4 all over.
 integer stage=0,c[0:4];reg measuring=0;
 task cut_read;integer b,w;begin
  stage=0;
  if(!cut)wr(16'h171,0);if(!cut)wr(16'h174,0);if(!cut)wr(16'h175,8'h08);if(!cut)wr(16'h177,8'ha0);
  r=16'h80;while(!cut&&(r[7]||!r[3]))rd(16'h376);
  for(w=0;w<6&&!cut;w=w+1)io(1,16'h170,w==0?16'h0028:w==2?16'h1e00:w==4?16'h0002:16'h0);
  for(b=0;b<2*2048/BYTES&&!cut;b=b+1)begin
   stage=1;r=16'h80;while(!cut&&(r[7]||!r[3]))rd(16'h376);if(!cut)stage=2;
   for(w=0;w<BYTES/2&&!cut;w=w+1)io(0,16'h170,0);
   if(!cut)outstanding=0;
  end
  if(!cut)begin stage=3;r=16'h80;while(!cut&&(r[7]||r[3]))rd(16'h376);if(!cut)stage=4;end
  while(!cut&&!measuring)rd(16'h376);
 end endtask

 integer event_number,first,last,step,phase,cuts=0;
 task resets;begin
  if(!$value$plusargs("first=%d",first))first=0;if(!$value$plusargs("last=%d",last))last=100000;if(!$value$plusargs("step=%d",step))step=997;
  if($test$plusargs("measure"))begin
   measuring=1;
   fork cut_read;begin while(!(iv&&ir&&iw&&ip==16'h177))@(posedge clk);i=0;while(stage!=4)begin @(posedge clk);i=i+1;end end join
   $display("LENGTH %0d",i);$finish;#1;
  end
  for(i=0;i<5;i=i+1)c[i]=0;
  for(phase=first;phase<=last;phase=phase+step)begin
   cuts=cuts+1;cut=0;drop=0;
   fork
    cut_read;
    begin
     while(!(iv&&ir&&iw&&ip==16'h177))@(posedge clk);
     repeat(phase)@(posedge clk);c[stage]=c[stage]+1;cut=1;
     if(event_number==2)begin #2;drop=1;reset=1;iv=0;given_up=1;outstanding=0;end
    end
   join
   if(event_number==2)begin repeat(phase%5==0?3000:2+phase%40)@(negedge clk);reset=0;@(negedge clk);drop=0;end
   else begin
    if(event_number==1)wr(16'h177,8'h08);
    else begin wr(16'h376,8'h04);expect_(16'h376,8'h80,"SRST set");wr(16'h376,8'h00);end
    given_up=1;outstanding=0;
   end
   // Before Status is read, which clears the interrupt.
   cut=0;irqs0=irqs;if(irq)bad("interrupt after the reset");
   expect_(16'h177,8'h00,"Status after the reset");expect_(16'h171,8'h01,"Error after the reset");signature(8'h00,"signature after the reset");
   if(irq||audio)bad("interrupt or audio after the reset");
   packet_command(read10(70+cuts%50,1),16'd2048,0,"READ(10) after the reset");sectors(70+cuts%50,1,"READ(10) after the reset");if(status_end!==8'h50)bad("READ(10) after the reset");
   packet_command(96'h0,16'd2048,0,"TEST UNIT READY after the reset");if(status_end!==8'h50)bad("TEST UNIT READY after the reset");
  end
  $display("CUTS packet %0d wait %0d out %0d finish %0d end %0d",c[0],c[1],c[2],c[3],c[4]);
  if(errors==0&&!storage_failed)$display("PASS CD RESET: event %0d, %0d phases, %0d to %0d clocks after PACKET",event_number,cuts,first,last);
  else $display("FAIL CD RESET: event %0d, %0d errors in %0d phases",event_number,errors,cuts);
  $finish;
 end endtask
 initial begin
  repeat(20)@(negedge clk);power=0;repeat(20)@(negedge clk);reset=0;
  wait(serving);
  if(audio)bad("audio before a command");
  if(types!==8'ha4||features!==32'h00000200)begin $display("FAIL core type %h features %h",types,features);errors=errors+1;end
  found=0;for(i=0;i<180;i=i+1)if(text[8*i+:144]=="S3C,CUEISO,CD-ROM;")found=1;if(!found)bad("no menu entry");
  if(!$value$plusargs("pause=%d",pause))pause=0;
  if($value$plusargs("resets=%d",event_number))begin disc=1;sense(0,0,0);resets;end
  // ---- After power on: signature, Error 01h, Status 00h (9.1, 9.2).
  expect_(16'h177,8'h00,"Status after power on");expect_(16'h376,8'h00,"Alternate Status after power on");
  expect_(16'h171,8'h01,"Error after power on");signature(8'h00,"signature after power on");
  if(irq)bad("interrupt after power on");
  // ---- Device 1 is absent (9.16.1).
  wr(16'h176,8'hb0);
  expect_(16'h177,8'h00,"Status of device 1");expect_(16'h376,8'h00,"Alternate Status of device 1");
  expect_(16'h172,8'h01,"count with device 1");expect_(16'h174,8'h14,"cylinder with device 1");
  seen=commands;wr(16'h177,8'ha1);wr(16'h177,8'hec);repeat(20000)@(negedge clk);
  expect_(16'h177,8'h00,"device 1 took a command");
  if(commands!=seen||irq)bad("device 1 took a command");
  wr(16'h172,8'h5a);expect_(16'h172,8'h5a,"count written with device 1");
  wr(16'h176,8'ha0);expect_(16'h176,8'ha0,"Device/Head");
  expect_(16'h177,8'h00,"device 1 took a command");
  // ---- The other ports go on, these stay.
  seen=next_count;
  rd(16'h1f0);if(r!==16'h5af1)bad("1F0h");rd(16'h1f7);if(r!==16'h5af8)bad("1F7h");rd(16'h3f6);if(r!==16'h5af7)bad("3F6h");
  rd(16'h3f7);if(r!==16'h5af8)bad("3F7h");rd(16'h377);if(r!==16'h5a78)bad("377h");rd(16'h16f);if(r!==16'h5a70)bad("16Fh");rd(16'h178);if(r!==16'h5a79)bad("178h");
  rd(16'h375);if(r!==16'h5a76)bad("375h");
  wr(16'h3f6,8'h04);if(!next_write||next_port!==16'h03f6||next_data[7:0]!==8'h04)bad("3F6h written");
  wr(16'h377,8'h55);if(!next_write||next_port!==16'h0377)bad("377h written");
  if(next_count!=seen+10||next_card!=0||ie!==2'd2)bad("ports that go on");
  expect_(16'h376,8'h00,"3F6h reached the card");
  rd(16'h170);if(ie!==2'd0)bad("error of the card");
  if(next_card!=0||next_count!=seen+10)bad("the card's ports went on");
  // ---- IDENTIFY DEVICE: aborted, with the signature (8.12.5.2).
  irqs0=irqs;wr(16'h172,8'h00);wr(16'h177,8'hec);repeat(4)@(negedge clk);
  if(!irq)bad("no interrupt for IDENTIFY DEVICE");
  expect_(16'h376,8'h51,"IDENTIFY DEVICE");@(negedge clk);if(!irq)bad("Alternate Status took the interrupt");
  expect_(16'h177,8'h51,"IDENTIFY DEVICE");@(negedge clk);if(irq)bad("interrupt after Status");
  expect_(16'h171,8'h04,"IDENTIFY DEVICE");signature(8'ha0,"IDENTIFY DEVICE");
  if(commands!=0)bad("IDENTIFY DEVICE reached the microcontroller");
  // ---- IDENTIFY PACKET DEVICE: one block of 512 bytes, PIO data in (9.7).
  irqs0=irqs;wr(16'h177,8'ha1);
  rd(16'h376);if(!r[7])bad("no BSY after the command");
  // A command written while BSY is set is ignored.
  wr(16'h177,8'hec);wr(16'h177,8'h00);rd(16'h376);if(!r[7]||r[0]||irq)bad("a command taken with BSY set");
  wait_irq("IDENTIFY PACKET DEVICE");expect_(16'h177,8'h58,"IDENTIFY PACKET DEVICE");
  for(i=0;i<256;i=i+1)begin io(0,16'h170,0);
   if(r!==(i==49?16'h0200:{identify_byte(2*i+1),identify_byte(2*i)}))begin if(errors<10)$display("FAIL identify word %0d: %h",i,r);errors=errors+1;end end
  outstanding=0;
  expect_(16'h177,8'h50,"after IDENTIFY PACKET DEVICE");
  repeat(3000)@(negedge clk);if(irqs!=irqs0+1||irq)bad("interrupts of IDENTIFY PACKET DEVICE");
  // ---- No disc.
  packet_command(96'h0,16'd2048,0,"TEST UNIT READY, no disc");ends(8'h51,8'h24,1,"TEST UNIT READY, no disc");
  packet_command({8'h03,24'h0,8'd16,56'h0},16'd2048,0,"REQUEST SENSE");ends(8'h50,0,2,"REQUEST SENSE");same_as_sent("REQUEST SENSE");
  if(got_n!=16||got[2]!==8'h02||got[12]!==8'h3a)bad("sense data");
  packet_command(read10(16,1),16'd2048,0,"READ(10), no disc");ends(8'h51,8'h24,1,"READ(10), no disc");
  packet_command({8'h25,88'h0},16'd2048,0,"READ CAPACITY, no disc");ends(8'h51,8'h24,1,"READ CAPACITY, no disc");
  // ---- A disc.
  disc=1;
  packet_command(96'h0,16'd2048,0,"TEST UNIT READY");ends(8'h50,0,1,"TEST UNIT READY");
  packet_command({8'h12,24'h0,8'd36,56'h0},16'd2048,0,"INQUIRY");ends(8'h50,0,2,"INQUIRY");same_as_sent("INQUIRY");
  if(got_n!=36||block_n!=1||got[0]!==8'h05)bad("INQUIRY data");
  packet_command({8'h25,88'h0},16'd2048,0,"READ CAPACITY");ends(8'h50,0,2,"READ CAPACITY");same_as_sent("READ CAPACITY");
  if(got_n!=8)bad("READ CAPACITY data");
  packet_command({8'h43,48'h0,16'd20,24'h0},16'd2048,0,"READ TOC");ends(8'h50,0,2,"READ TOC");same_as_sent("READ TOC");
  if(got_n!=20)bad("READ TOC data");
  // Byte count limits: 2,048, FFFEh, 0, FFFFh, an odd one, small ones.
  packet_command(read10(16,3),16'd2048,0,"READ(10) of 3, limit 2048");ends(8'h50,0,(6144+BYTES-1)/BYTES+1,"READ(10) of 3");sectors(16,3,"READ(10) of 3");
  if(first_block!=(BYTES<2048?BYTES:2048))bad("blocks with limit 2048");
  packet_command(read10(32'h00012345,2),16'hfffe,0,"READ(10) of 2, limit FFFEh");sectors(32'h00012345,2,"limit FFFEh");
  if(status_end!==8'h50||block_n!=2*((2048+BYTES-1)/BYTES)||first_block!=(BYTES<2048?BYTES:2048))bad("blocks with limit FFFEh");
  packet_command(read10(7,2),16'h0000,0,"READ(10) of 2, limit 0");sectors(7,2,"limit 0");
  if(status_end!==8'h50||first_block!=(BYTES<2048?BYTES:2048))bad("blocks with limit 0");
  packet_command(read10(8,1),16'hffff,0,"READ(10), limit FFFFh");sectors(8,1,"limit FFFFh");
  if(status_end!==8'h50||first_block!=(BYTES<2048?BYTES:2048))bad("blocks with limit FFFFh");
  packet_command(read10(300,1),16'h00ff,0,"READ(10), limit 255");ends(8'h50,0,10,"limit 255");sectors(300,1,"limit 255");
  if(block_n!=9||first_block!=254||last_block!=16)bad("blocks with limit 255");
  packet_command(read10(301,1),16'd1024,0,"READ(10), limit 1024");ends(8'h50,0,3,"limit 1024");sectors(301,1,"limit 1024");
  if(block_n!=2||first_block!=1024)bad("blocks with limit 1024");
  packet_command({8'h12,24'h0,8'd36,56'h0},16'd7,0,"INQUIRY, limit 7");ends(8'h50,0,7,"INQUIRY, limit 7");same_as_sent("INQUIRY, limit 7");
  if(got_n!=36||block_n!=6||first_block!=6)bad("blocks with limit 7");
  packet_command({8'h03,24'h0,8'd15,56'h0},16'd2048,0,"REQUEST SENSE of 15");ends(8'h50,0,2,"REQUEST SENSE of 15");same_as_sent("REQUEST SENSE of 15");
  if(got_n!=15||block_n!=1||first_block!=15)bad("an odd block");
  packet_command({8'h03,24'h0,8'd15,56'h0},16'd15,0,"REQUEST SENSE of 15, limit 15");ends(8'h50,0,3,"limit 15");same_as_sent("limit 15");
  if(got_n!=15||block_n!=2||first_block!=14||last_block!=1)bad("blocks with limit 15");
  packet_command({8'h12,24'h0,8'd5,56'h0},16'd1,0,"INQUIRY of 5, limit 1");ends(8'h50,0,6,"limit 1");same_as_sent("limit 1");
  if(got_n!=5||block_n!=5||first_block!=1)bad("blocks with limit 1");
  packet_command({8'h12,88'h0},16'd2048,0,"INQUIRY of 0");ends(8'h50,0,1,"INQUIRY of 0");if(got_n!=0)bad("data of INQUIRY of 0");
  // Errors of the unit.
  packet_command({8'h5a,48'h0,16'd24,24'h0},16'd2048,0,"MODE SENSE(10)");ends(8'h51,8'h54,1,"MODE SENSE(10)");
  packet_command({8'hf5,88'h0},16'd2048,0,"unknown command");ends(8'h51,8'h54,1,"unknown command");
  packet_command({8'h03,24'h0,8'd16,56'h0},16'd2048,0,"REQUEST SENSE");ends(8'h50,0,2,"REQUEST SENSE");
  if(got[2]!==8'h05||got[12]!==8'h3a)bad("sense data after the unknown command");
  // ---- MODE SELECT(10): the host writes the parameter list.
  got_n=0;sent_n=0;irqs0=irqs;parameter_n=0;
  wr(16'h171,0);wr(16'h174,8'h00);wr(16'h175,8'h08);wr(16'h177,8'ha0);wait_ready("MODE SELECT");
  expect_(16'h172,8'h01,"MODE SELECT");
  io(1,16'h170,16'h0055);io(1,16'h170,0);io(1,16'h170,0);io(1,16'h170,16'h0000);io(1,16'h170,16'h0015);io(1,16'h170,0);
  wait_irq("MODE SELECT list");rd(16'h177);if(!r[3]||r[7]||r[0])bad("MODE SELECT list");
  expect_(16'h172,8'h00,"MODE SELECT list");expect_(16'h174,8'd21,"MODE SELECT list");expect_(16'h175,8'd0,"MODE SELECT list");
  for(i=0;i<11;i=i+1)begin if(i==10)begin rd(16'h376);if(!r[3])bad("DRQ falls before the last word of the list");end io(1,16'h170,{8'(2*i+34),8'(2*i+33)});end
  rd(16'h376);if(r[3]||!r[7])bad("after the list");
  wait_irq("MODE SELECT");expect_(16'h177,8'h50,"MODE SELECT");expect_(16'h172,8'h03,"MODE SELECT");
  if(irqs!=irqs0+2||parameter_n!=21)bad("MODE SELECT");
  for(i=0;i<21;i=i+1)if(parameters[i]!==8'(i+33))begin bad("parameter list");i=21;end
  // ---- nIEN.
  wr(16'h376,8'h02);seen=irqs;
  packet_command(read10(40,2),16'd2048,1,"READ(10) with nIEN");sectors(40,2,"READ(10) with nIEN");
  if(irqs!=seen||status_end!==8'h50)bad("READ(10) with nIEN");
  packet_command(96'h0,16'd2048,1,"TEST UNIT READY with nIEN");
  wr(16'h177,8'hec);repeat(4)@(negedge clk);if(irq)bad("interrupt with nIEN");
  wr(16'h376,8'h00);@(negedge clk);if(!irq)bad("the interrupt is not kept behind nIEN");
  wr(16'h176,8'hb0);@(negedge clk);if(irq)bad("interrupt with device 1 selected");
  rd(16'h177);wr(16'h176,8'ha0);@(negedge clk);if(!irq)bad("Status of device 1 took the interrupt");
  rd(16'h177);@(negedge clk);if(irq)bad("interrupt after Status");
  // ---- Commands the device answers itself.
  seen=commands;
  irqs0=irqs;wr(16'h177,8'h90);repeat(4)@(negedge clk);expect_(16'h177,8'h00,"EXECUTE DEVICE DIAGNOSTIC");expect_(16'h171,8'h01,"EXECUTE DEVICE DIAGNOSTIC");
  signature(8'h00,"EXECUTE DEVICE DIAGNOSTIC");if(irqs!=irqs0+1)bad("interrupt of EXECUTE DEVICE DIAGNOSTIC");
  wr(16'h176,8'hb0);irqs0=irqs;wr(16'h173,8'h77);wr(16'h177,8'h90);repeat(4)@(negedge clk);
  expect_(16'h173,8'h01,"EXECUTE DEVICE DIAGNOSTIC with device 1");expect_(16'h176,8'h00,"EXECUTE DEVICE DIAGNOSTIC with device 1");rd(16'h177);
  wr(16'h177,8'h00);expect_(16'h177,8'h51,"NOP");expect_(16'h171,8'h04,"NOP");
  wr(16'h171,8'h03);wr(16'h172,8'h08);wr(16'h177,8'hef);@(negedge clk);if(!irq)bad("no interrupt for SET FEATURES");expect_(16'h177,8'h50,"SET FEATURES, PIO");
  wr(16'h171,8'h03);wr(16'h172,8'h0c);wr(16'h177,8'hef);expect_(16'h177,8'h50,"SET FEATURES, PIO mode 4");
  wr(16'h171,8'h03);wr(16'h172,8'h00);wr(16'h177,8'hef);expect_(16'h177,8'h50,"SET FEATURES, PIO default");
  // Device 1 is absent also while device 0 shows DRDY.
  wr(16'h176,8'hb0);expect_(16'h177,8'h00,"Status of device 1 with device 0 ready");expect_(16'h376,8'h00,"Alternate Status of device 1 with device 0 ready");
  wr(16'h176,8'ha0);expect_(16'h177,8'h50,"Status of device 0 again");
  wr(16'h171,8'h03);wr(16'h172,8'h22);wr(16'h177,8'hef);expect_(16'h177,8'h51,"SET FEATURES, DMA mode");
  wr(16'h171,8'h03);wr(16'h172,8'h10);wr(16'h177,8'hef);expect_(16'h177,8'h51,"SET FEATURES, mode 10h");
  wr(16'h171,8'h02);wr(16'h172,8'h08);wr(16'h177,8'hef);expect_(16'h177,8'h51,"SET FEATURES, other");
  wr(16'h171,8'h01);wr(16'h174,0);wr(16'h175,8'h08);wr(16'h177,8'ha0);expect_(16'h177,8'h51,"PACKET with DMA");expect_(16'h171,8'h04,"PACKET with DMA");
  wr(16'h177,8'h20);expect_(16'h177,8'h51,"READ SECTORS");
  wr(16'h177,8'he5);expect_(16'h177,8'h51,"CHECK POWER MODE");
  repeat(20000)@(negedge clk);if(commands!=seen)bad("a command of the device reached the microcontroller");
  // ---- A host that takes its time for the command packet, and one that reads
  // the data port with no block there and writes it with a block to read.
  wr(16'h176,8'ha0);disc=1;sense(0,0,0);
  slow=1;packet_command(read10(33,2),16'd2048,0,"READ(10) from a slow host");sectors(33,2,"READ(10) from a slow host");slow=0;
  if(status_end!==8'h50)bad("READ(10) from a slow host");
  if({cdb[0],cdb[3],cdb[4],cdb[5],cdb[8]}!==40'h2800002102)bad("the command packet of a slow host");
  stray=1;packet_command(read10(36,2),16'd2048,0,"READ(10) with stray accesses");sectors(36,2,"READ(10) with stray accesses");stray=0;
  if(status_end!==8'h50||strays<50)bad("READ(10) with stray accesses");
  packet_command(96'h0011_2233_4455_6677_8899_aabb,16'd2048,0,"all bytes of a command packet");
  if({cdb[0],cdb[1],cdb[2],cdb[3],cdb[4],cdb[5],cdb[6],cdb[7],cdb[8],cdb[9],cdb[10],cdb[11]}!==96'h0011_2233_4455_6677_8899_aabb)bad("all bytes of a command packet");
  // IDENTIFY PACKET DEVICE after a packet command has its own word 49 again.
  wr(16'h177,8'ha1);wait_irq("IDENTIFY after PACKET");rd(16'h177);
  for(i=0;i<256;i=i+1)begin io(0,16'h170,0);if(i==49&&r!==16'h0200)bad("word 49 after a packet command");end
  outstanding=0;
  seen=commands;
  // ---- DEVICE RESET (9.4), also while the command packet is awaited.
  wr(16'h176,8'ha0);wr(16'h172,8'h33);irqs0=irqs;wr(16'h177,8'h08);
  expect_(16'h177,8'h00,"DEVICE RESET");expect_(16'h171,8'h01,"DEVICE RESET");signature(8'ha0,"DEVICE RESET");
  if(irqs!=irqs0||irq)bad("interrupt of DEVICE RESET");
  seen=timeouts;wr(16'h171,0);wr(16'h174,0);wr(16'h175,8'h08);wr(16'h177,8'ha0);wait_ready("PACKET before DEVICE RESET");
  rd(16'h177);if(!r[3])bad("PACKET before DEVICE RESET");given_up=1;
  wr(16'h177,8'h08);expect_(16'h177,8'h00,"DEVICE RESET in a command");signature(8'ha0,"DEVICE RESET in a command");
  // A new command waits until the microcontroller has given the old one up.
  wr(16'h171,0);wr(16'h174,0);wr(16'h175,8'h08);wr(16'h177,8'ha0);
  repeat(200000)@(negedge clk);expect_(16'h177,8'h80,"a command behind one given up");
  packet_command(read10(50,1),16'd2048,0,"READ(10) after DEVICE RESET");sectors(50,1,"READ(10) after DEVICE RESET");
  if(status_end!==8'h50||timeouts!=seen+1)bad("the microcontroller did not wait for the packet given up");
  // ---- SRST (9.3) in the middle of a block of a READ(10) of 3.
  wr(16'h171,0);wr(16'h174,0);wr(16'h175,8'h08);wr(16'h177,8'ha0);wait_ready("READ(10) before SRST");
  for(i=0;i<6;i=i+1)io(1,16'h170,i==0?16'h0028:i==2?16'h3c00:i==4?16'h0003:16'h0);
  wait_irq("READ(10) before SRST");rd(16'h177);for(i=0;i<100;i=i+1)io(0,16'h170,0);
  given_up=1;total_blocks=blocks;irqs0=irqs;
  wr(16'h376,8'h04);expect_(16'h376,8'h80,"SRST set");expect_(16'h177,8'h80,"SRST set");
  wr(16'h172,8'h99);wr(16'h177,8'ha1);
  wr(16'h376,8'h00);expect_(16'h177,8'h00,"SRST cleared");expect_(16'h171,8'h01,"SRST cleared");signature(8'h00,"SRST");
  outstanding=0;
  // The microcontroller ends its READ(10) alone; nothing of it shows.
  t=0;while(given_up&&t<8000000)begin @(negedge clk);t=t+1;end
  if(given_up||blocks!=total_blocks+2*((2048+BYTES-1)/BYTES)+(BYTES<2048?1:0))bad("the microcontroller did not end the command given up");
  expect_(16'h177,8'h00,"after the command given up");expect_(16'h171,8'h01,"after the command given up");signature(8'h00,"after the command given up");
  if(irqs!=irqs0||irq)bad("interrupt of a command given up");
  packet_command(read10(60,2),16'd2048,0,"READ(10) after SRST");sectors(60,2,"READ(10) after SRST");if(status_end!==8'h50)bad("READ(10) after SRST");
  // ---- The machine's reset in a command.
  wr(16'h171,0);wr(16'h174,0);wr(16'h175,8'h08);wr(16'h177,8'ha0);wait_ready("PACKET before reset");
  for(i=0;i<6;i=i+1)io(1,16'h170,i==0?16'h0028:i==2?16'h4600:i==4?16'h0002:16'h0);
  wait_irq("READ(10) before reset");given_up=1;
  @(negedge clk);reset=1;repeat(8)@(negedge clk);reset=0;outstanding=0;
  expect_(16'h177,8'h00,"reset");signature(8'h00,"reset");
  t=0;while(given_up&&t<8000000)begin @(negedge clk);t=t+1;end
  packet_command(read10(70,1),16'd2048,0,"READ(10) after reset");sectors(70,1,"READ(10) after reset");if(status_end!==8'h50)bad("READ(10) after reset");
  // ---- The status bits while the bytes of a frame wait: a block of 2
  // bytes, then the queue is held while the next one is written; then the
  // end of a command with the queue held.
  stall=1;packet_command({8'h12,24'h0,8'd4,56'h0},16'd2,0,"INQUIRY with the queue held");ends(8'h50,0,3,"INQUIRY with the queue held");same_as_sent("INQUIRY with the queue held");
  stall=0;
  hold_end=1;packet_command(96'h0,16'd2048,0,"TEST UNIT READY with the queue held");ends(8'h50,0,1,"TEST UNIT READY with the queue held");
  t=0;while(hold_end&&t<400000)begin @(negedge clk);t=t+1;end
  packet_command(read10(80,1),16'd2048,0,"READ(10) at the end");sectors(80,1,"READ(10) at the end");if(status_end!==8'h50)bad("READ(10) at the end");
  repeat(2000)@(negedge clk);
  $display("commands %0d, blocks %0d, polls %0d, frames %0d, no-operation %0d, time-outs %0d, limits out of range %0d, interrupts %0d",commands,blocks,polls,frames,nops,timeouts,limit_seen,irqs);
  if(leaked!=0)begin $display("FAIL %0d commands of the device reached the microcontroller",leaked);errors=errors+1;end
  if(overwritten!=0)begin $display("FAIL %0d blocks written over one not read",overwritten);errors=errors+1;end
  if(stale!=0)begin $display("FAIL %0d stale status bits",stale);errors=errors+1;end
  if(limit_seen!=0)begin $display("FAIL %0d byte count limits out of range",limit_seen);errors=errors+1;end
  if(storage_failed)bad("storage failed");
  if(next_card!=0)bad("the card's ports went on");
  // The room answer: byte 7 of a C0h frame.
  if(!audio)bad("no audio after a read");
  serving=0;#40000;
  room=1;#200;on(0);spi(8'hc0);repeat(6)spi(0);spi(0);if(in!==8'h01)bad("room");off;
  room=0;#200;on(0);spi(8'hc0);repeat(6)spi(0);spi(0);if(in!==8'h00)bad("no room");off;serving=1;
  // DEVICE RESET ends the audio; a command that neither reads nor plays does
  // not start it, one that does, does.
  wr(16'h177,8'h08);repeat(4)@(negedge clk);if(audio)bad("audio after DEVICE RESET");
  wr(16'h177,8'ha0);wait_ready("TEST UNIT READY");for(i=0;i<6;i=i+1)io(1,16'h170,i==1?16'h4545:16'h0000);if(audio)bad("audio after TEST UNIT READY");
  wait_irq("TEST UNIT READY");rd(16'h177);
  wr(16'h177,8'ha0);wait_ready("PLAY AUDIO MSF");for(i=0;i<6;i=i+1)io(1,16'h170,i==0?16'h0047:16'h0000);if(!audio)bad("no audio after PLAY AUDIO MSF");
  wait_irq("PLAY AUDIO MSF");rd(16'h177);
  wr(16'h376,8'h04);repeat(4)@(negedge clk);if(audio)bad("audio after SRST");wr(16'h376,8'h00);
  // Without the card its ports go on and it has no interrupt.
  repeat(4)@(negedge clk);fitted=0;io(0,16'h0177,0);io(1,16'h0376,16'h0000);io(0,16'h0170,0);repeat(4)@(negedge clk);
  if(next_card!=3)bad("ports without the card");
  force dut.interrupt=1;force dut.nien=0;force dut.head=0;#1;if(irq)bad("interrupt without the card");fitted=1;#1;if(!irq)bad("interrupt with the card");
  release dut.interrupt;release dut.nien;release dut.head;
  if(errors==0)$display("PASS SiDi CD-ROM: buffer %0d bytes",BYTES);else $display("FAIL %0d errors",errors);
  $finish;
 end
 initial begin #400000000;if($test$plusargs("pause"))#(64'd3600000000);$display("FAIL time");$fatal(1);end
endmodule
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);assign outclk=inclk[0];endmodule
