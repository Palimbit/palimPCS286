// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). A reset in the middle of a disk command:
// the fixed disk (pcs286_ata_pio) on the MiSTer image service
// (pcs286_mister_media), against a model of the host. For each phase, in
// clocks from the command to the reset, one command is started and cut by SRST
// (3F6h) or by a reset of the machine; then a VERIFY, a write and a read of
// other sectors must end well with the right data, and the image may differ
// only in the sectors of the cut command, each of them all old or all new.
// +write, +sectors=<n>, +event=0 SRST, 1 SRST held, 2 machine reset,
// +wait=<host clocks before a sector is served>, +step=, +first=, +last=.
// The guest reads the status without a pause, so a reset falls between two of
// its accesses. With +quiet it does nothing after the command: the reset then
// falls on each clock asked for, also on that of the request of the sector.
// With +whole the last phase must fall after the end of the command.
// +measure only tells how many clocks the whole command takes. The last line
// has the number of phases cut in each state of the drive (IDLE, COMMAND,
// REQUEST, WAIT_BLOCK, PIO_IN, PIO_OUT, ECC_IN, ECC_OUT).
`timescale 1ns/1ps
module ata_reset_tb;
 localparam integer HELD=68;            // four tracks of 17 sectors
 reg clk=0;always #10 clk=~clk;
 reg service_clk=0;always #17.777778 service_clk=~service_clk;
 reg reset_n=0,client_up=0;
 reg [2:0] img_mounted=0,sd_ack=0;reg [63:0] img_size=0;
 wire [2:0] sd_rd,sd_wr;wire [31:0] sd_lba;wire [7:0] sd_buff_din;
 reg sd_buff_wr=0;reg [13:0] sd_buff_addr=0;reg [7:0] sd_buff_dout=0;
 wire fault,service_pending,hdd_present,hdd_40,hdd_writable;
 wire block_valid,block_ready,block_write,block_load_valid,block_rsp_valid,block_rsp_ready,block_error;
 wire [31:0] block_lba;wire [7:0] block_read_index,block_load_index;wire [15:0] block_read_data,block_load_data;
 pcs286_mister_media #(.TIMEOUT_CYCLES(400000)) service(
  .clk(clk),.service_clk(service_clk),.reset_n(reset_n),.client_up(client_up),.allow_writes(1'b1),.img_readonly(1'b0),
  .img_mounted(img_mounted),.img_size(img_size),.sd_rd(sd_rd),.sd_wr(sd_wr),.sd_lba(sd_lba),.sd_buff_din(sd_buff_din),.sd_ack(sd_ack),
  .sd_buff_wr(sd_buff_wr),.sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),.fault(fault),.service_pending(service_pending),
  .media_present(),.media_720(),.media_valid(1'b0),.media_ready(),.media_address(21'b0),.media_rsp_valid(),.media_rsp_ready(1'b1),
  .media_rdata(),.media_error(),.media_write(1'b0),.media_wdata(8'b0),.media_writable(),
  .hdd_present(hdd_present),.hdd_40(hdd_40),.hdd_writable(hdd_writable),
  .block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),
  .block_load_index(block_load_index),.block_load_data(block_load_data),.block_rsp_valid(block_rsp_valid),
  .block_rsp_ready(block_rsp_ready),.block_error(block_error),
  .nv_mount_valid(),.nv_mount_present(),.nv_mount_writable(),.nv_mount_epoch(),
  .nv_req_valid(1'b0),.nv_req_write(1'b0),.nv_req_slot(1'b0),.nv_req_epoch(32'b0),.nv_req_ready(),
  .nv_write_valid(1'b0),.nv_write_index(9'b0),.nv_write_data(8'b0),.nv_write_ready(),
  .nv_rsp_valid(),.nv_rsp_error(),.nv_rsp_ready(1'b1),.nv_read_addr(9'b0),.nv_read_data());
 reg req_valid=0,req_write=0,req_word=0;reg [15:0] req_port=0,req_wdata=0;
 wire req_ready,rsp_valid,irq14;wire [15:0] rsp_rdata;wire [1:0] rsp_error;
 pcs286_ata_pio drive(.clk(clk),.reset(!client_up),.req_valid(req_valid),.req_ready(req_ready),.req_write(req_write),.req_word(req_word),
  .req_debug(1'b0),.req_port(req_port),.req_wdata(req_wdata),.rsp_valid(rsp_valid),.rsp_ready(1'b1),.rsp_rdata(rsp_rdata),.rsp_error(rsp_error),
  .irq14(irq14),.media_present(hdd_present),.model_40(hdd_40),.media_writable(hdd_writable),
  .block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),
  .block_load_index(block_load_index),.block_load_data(block_load_data),.block_rsp_valid(block_rsp_valid),
  .block_rsp_ready(block_rsp_ready),.block_error(block_error));
 // ---- Host: one sector at a time from the first HELD sectors of the image.
 reg [15:0] store[0:HELD*256-1];
 integer host_wait=30,hk,outside=0;reg hw;reg [31:0] hl;
 initial forever begin
  @(negedge service_clk);
  if(sd_rd[2]||sd_wr[2])begin
   repeat(host_wait)@(negedge service_clk);
   if(sd_rd[2]||sd_wr[2])begin
    hw=sd_wr[2];hl=sd_lba;if(hl>=HELD)outside=outside+1;
    sd_ack=4;sd_buff_addr=0;repeat(3)@(negedge service_clk);
    for(hk=0;hk<512;hk=hk+1)begin
     sd_buff_addr=14'(hk);
     if(hw)begin repeat(2)@(negedge service_clk);
      if(hl<HELD)begin if(hk&1)store[hl*256+hk/2][15:8]=sd_buff_din;else store[hl*256+hk/2][7:0]=sd_buff_din;end end
     else begin sd_buff_dout=hl>=HELD?8'h00:hk&1?store[hl*256+hk/2][15:8]:store[hl*256+hk/2][7:0];sd_buff_wr=1;@(negedge service_clk);end
    end
    if(hw)begin sd_buff_addr=512;repeat(2)@(negedge service_clk);end
    sd_buff_wr=0;repeat(2)@(negedge service_clk);sd_ack=0;repeat(20)@(negedge service_clk);
   end
  end
 end
 // ---- Guest. cut ends an access that waits, and every loop.
 integer wrong=0,cases=0,phase=0;reg cut=0;reg [15:0] q;integer pause=6;
 task bad(input string what,input integer v);begin wrong=wrong+1;if(wrong<=20)$display("  WRONG phase %0d: %s (%0h)",phase,what,v);end endtask
 task io(input w,word,input [15:0] port,data);begin
  @(negedge clk);req_valid=1;req_write=w;req_word=word;req_port=port;req_wdata=data;
  while(!req_ready)@(negedge clk);
  @(negedge clk);req_valid=0;while(!rsp_valid)@(negedge clk);q=rsp_rdata;
  // The pause between two bus cycles.
  repeat(pause)@(negedge clk);
 end endtask
 task command(input [7:0] code,input integer lba,n);begin
  io(1,0,16'h1f2,16'(n));io(1,0,16'h1f3,16'(lba%17+1));io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0|16'(lba/17));io(1,0,16'h1f7,code);
 end endtask
 // Not busy; expects DRQ or the end of the command without an error.
 task settle(input drq,input string what);integer t;begin
  t=0;do begin io(0,0,16'h3f6,0);t=t+1;end while(q[7]&&t<200000&&!cut);
  if(!cut)begin if(t>=200000)bad({what,": BSY never clears"},q);else if(q[3]!=drq||q[0])bad({what,": status"},q);end
 end endtask
 function [15:0] value(input integer g,lba,k);value=16'(g*16'h4d31+lba*16'h0107+k*3);endfunction
 // One command, sector by sector; checks what it reads unless it is cut.
 task transfer(input w,input integer lba,n,g,input string what);integer s,k;begin
  command(w?8'h30:8'h20,lba,n);
  for(s=0;s<n&&!cut;s=s+1)begin
   settle(1,what);
   for(k=0;k<256&&!cut;k=k+1)begin
    io(w,1,16'h1f0,value(g,lba+s,k));
    if(!w&&!cut&&q!==store[(lba+s)*256+k])begin if(k==0||k==255)bad({what,": data"},q);end
   end
  end
  if(!cut)settle(0,what);
 end endtask
 task restart;integer t;begin
  client_up=0;repeat(40)@(negedge clk);client_up=1;
  t=0;while(!hdd_present&&t<20000)begin @(negedge clk);t=t+1;end
  if(!hdd_present)bad("the disk is not there after the reset",0);
 end endtask
 integer event_number=0,sectors=1,first=0,last=3000,step=7,i,k,generation=1,news,olds;reg writing=0,quiet=0,done;integer seen[0:7];integer took;reg finished=0;
 localparam integer CUT=17,OTHER=40,READ=51;
 reg [15:0] old_data[0:HELD*256-1];
 initial begin
  if($value$plusargs("event=%d",i))event_number=i;if($value$plusargs("sectors=%d",i))sectors=i;if($value$plusargs("wait=%d",i))host_wait=i;
  if($value$plusargs("first=%d",i))first=i;if($value$plusargs("last=%d",i))last=i;if($value$plusargs("step=%d",i))step=i;
  writing=$test$plusargs("write")!=0;quiet=$test$plusargs("quiet")!=0;
  for(i=0;i<HELD;i=i+1)for(k=0;k<256;k=k+1)store[i*256+k]=value(0,i,k);
  repeat(20)@(negedge clk);reset_n=1;repeat(400)@(negedge clk);
  img_size=21411840;img_mounted=4;repeat(12)@(negedge service_clk);img_mounted=0;repeat(200)@(negedge service_clk);
  restart();
  for(i=0;i<8;i=i+1)seen[i]=0;
  if($test$plusargs("measure")!=0)begin
   fork
    transfer(writing,CUT,sectors,3,"whole command");
    begin while(!(req_valid&&req_ready&&req_write&&req_port==16'h1f7))@(posedge clk);took=0;forever begin @(posedge clk);took=took+1;end end
   join_any
   if(wrong!=0)$fatal(1,"FAIL ATA RESET: the whole command");
   $display("PASS CLOCKS %0d",took);$finish;
  end
  else for(phase=first;phase<=last;phase=phase+step)begin
   cases=cases+1;generation=generation+2;
   for(i=0;i<HELD*256;i=i+1)old_data[i]=store[i];
   cut=0;done=0;
   fork
    begin
     if(quiet)begin pause=0;command(writing?8'h30:8'h20,CUT,sectors);pause=6;end
     else transfer(writing,CUT,sectors,generation,"cut command");
     done=1;finished=!cut;
    end
    begin
     // From the clock the drive takes the command.
     while(!(req_valid&&req_ready&&req_write&&req_port==16'h1f7))@(posedge clk);
     if(!quiet)repeat(phase)@(posedge clk);cut=1;
    end
   join
   if(quiet)repeat(phase)@(negedge clk);
   // The program is at an access boundary here.
   seen[drive.state]=seen[drive.state]+1;
   if(event_number==2)restart();
   else begin
    io(1,0,16'h3f6,16'h0004);if(event_number==1)repeat(3000)@(negedge clk);
    io(1,0,16'h3f6,16'h0000);
   end
   cut=0;settle(0,"after the reset");
   if(irq14)bad("IRQ14 after the reset",0);
   command(8'h40,READ,1);settle(0,"VERIFY");
   transfer(1,OTHER,2,generation+1,"next write");transfer(0,READ,1,0,"next read");transfer(0,CUT,1,0,"read of the cut sector");
   wait(!service_pending);repeat(200)@(negedge clk);
   if(fault)bad("the image service has stopped",0);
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
  if($test$plusargs("whole")!=0&&!finished)bad("the last phase falls before the end of the command",last);
  if(wrong!=0)$fatal(1,"FAIL ATA RESET: %0d wrong in %0d phases",wrong,cases);
  $display("PASS ATA RESET: event %0d, %s %0d sectors, host wait %0d: %0d phases, %0d to %0d clocks after the command; states %0d %0d %0d %0d %0d %0d %0d %0d",event_number,writing?"write":"read",sectors,host_wait,cases,first,last,seen[0],seen[1],seen[2],seen[3],seen[4],seen[5],seen[6],seen[7]);
  $finish;
 end
 integer limit=4000;initial begin if($value$plusargs("limit=%d",limit))begin end repeat(limit)#1000000;$fatal(1,"FAIL ATA RESET: watchdog at phase %0d",phase);end
endmodule
