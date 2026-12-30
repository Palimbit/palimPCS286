// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// pcs286_sidi_ata against pcs286_ata_pio: the same accesses, each with its own
// image of the same content. After each access that can start something both
// come to rest; then the command block, Status, IRQ14, the words read and the
// list of blocks asked for (address, direction, words written) must be equal.
// While BSY is set only the access right after a sector is made, and SRST. Random commands,
// geometries, addresses near every limit, read-only media, image errors, short
// images, lost media, SRST and nIEN. +rounds, +seed, +from, +to.
`timescale 1ns/1ps
module sidi_ata_side #(parameter integer NEW=0)(input wire clk,reset,model_40,media_writable,media_present,input wire [3:0] fault,input wire [7:0] slow);
 reg req_valid=0,req_write=0,req_word=0,req_debug=0,rsp_ready=0;
 wire req_ready,rsp_valid,irq14;reg [15:0] req_port=0,req_wdata=0;
 wire [15:0] rsp_rdata;wire [1:0] rsp_error;
 wire block_valid,block_write,block_rsp_ready;wire [31:0] block_lba;
 reg block_ready=0,block_rsp_valid=0,block_error=0,block_load_valid=0;
 reg [7:0] block_read_index=0,block_load_index=0;reg [15:0] block_load_data=0;
 wire [15:0] block_read_data;
 /* verilator lint_off UNUSEDSIGNAL */ wire board_reset=0; /* verilator lint_on UNUSEDSIGNAL */
 generate if(NEW)begin:d pcs286_sidi_ata dut(.*);end else begin:d pcs286_ata_pio dut(.*);end endgenerate
 // The list of blocks as a running sum, and the image as a sum for each block.
 reg [31:0] list=0,requests=0,lba=0;reg active=0;integer j,held=0,longest=0;reg w;
 function automatic [31:0] mix(input [31:0] h,v);mix=({h[26:0],h[31:27]}^v)*32'h01000193+32'h9e37;endfunction
 initial forever begin
  @(negedge clk);
  if(block_valid)begin
   active=1;lba=block_lba;w=block_write;block_ready=1;list=mix(mix(list,lba),{31'b0,w});requests=requests+1;
   @(negedge clk);block_ready=0;
   for(j=0;j<256;j=j+1)if(w)begin block_read_index=8'(j);@(negedge clk);list=mix(list,{16'b0,block_read_data});end
    else if(!(fault==2&&j==255)&&!(fault==3&&j==40))begin
     if(fault==5&&j==40)begin block_load_valid=1;block_load_index=8'd41;@(negedge clk);end
     block_load_valid=1;block_load_index=8'(j);block_load_data=16'(mix(lba,j)>>7);
     if(j==255&&fault==4)begin block_rsp_valid=1;end
     @(negedge clk);block_load_valid=0;end
   if(!block_rsp_valid)begin
    repeat(slow)@(negedge clk);block_error=fault==1;block_rsp_valid=1;while(!block_rsp_ready)@(negedge clk);@(negedge clk);end
   block_rsp_valid=0;block_error=0;active=0;
  end
 end
 reg [15:0] value=0;reg [1:0] error=0;
 task io(input w,word,debug,input [15:0] p,d);begin
  @(negedge clk);req_valid=1;req_write=w;req_word=word;req_debug=debug;req_port=p;req_wdata=d;rsp_ready=d[0];held=0;
  #1;while(!req_ready)begin @(negedge clk);#1;held=held+1;end
  if(held>longest)longest=held;
  @(negedge clk);req_valid=0;while(!rsp_valid)@(negedge clk);
  value=rsp_rdata;error=rsp_error;rsp_ready=1;@(negedge clk);rsp_ready=0;
 end endtask
 // At rest: not BSY and nothing under way in the image.
 task rest;begin repeat(130)@(negedge clk);io(0,0,0,'h3f6,0);while(value[7]||active)begin repeat(60)@(negedge clk);io(0,0,0,'h3f6,0);end end endtask
endmodule

module sidi_ata_tb;
 reg clk=0;always #5 clk=!clk;
 reg reset=1,model_40=0,media_writable=1,media_present=1;reg [3:0] fault=0;reg [7:0] slow=3;
 sidi_ata_side #(0) a(.*);
 sidi_ata_side #(1) b(.*);
 integer rounds,seed,from,to,round=0,same=0,words=0,commands=0,failures=0,spt=17,hds=4,k,n,c,h,s;reg [31:0] r,t;reg [7:0] cmd;
 function automatic [31:0] rnd(input integer x);begin rnd=$urandom(seed);seed=seed+1;end endfunction
 task check(input [8*20-1:0] what,input [31:0] x,y);begin same=same+1;
  if(x!==y)begin $display("FAIL round %0d command %h %0s: %h/%h",round,cmd,what,x,y);$fatal(1);end end endtask
 task io(input w,word,input [15:0] p,d);begin
  fork a.io(w,word,0,p,d);b.io(w,word,0,p,d);join
  if(round>=from&&round<=to&&p!='h1f0)$display("%0d %0s %h %h %h/%h",round,w?"out":"in",p,d,a.value,b.value);
  check(w?"write":"read",{a.error,a.value},{b.error,b.value});end endtask
 task out(input [15:0] p,input [7:0] d);io(1,0,p,{8'(d*3),d});endtask
 task rest;begin fork a.rest;b.rest;join
  check("status",a.value,b.value);check("irq14",a.irq14,b.irq14);check("blocks",a.requests,b.requests);check("list",a.list,b.list);end endtask
 task registers;begin for(k=1;k<8;k=k+1)io(0,0,16'h1f0+16'(k),0);rest;end endtask
 task start(input [7:0] x);begin cmd=x;commands=commands+1;out('h1f7,x);rest;if(a.value[0])failures=failures+1;end endtask
 // The data phase, whole or cut short.
 task data(input integer limit);integer i;begin i=0;
  while(a.value[3]&&i<limit)begin
   if(r[31:30]==0)registers;
   for(n=0;n<256;n=n+1)begin io(cmd[7:4]==3||cmd==8'h50,1,'h1f0,16'(rnd(0)));words=words+1;end
   if(cmd[7:5]==1&&cmd[1])for(n=0;n<(b.d.dut.configured_40?7:4);n=n+1)begin if(n==1)io(0,1,'h1f0,0);io(cmd[4],0,'h1f0,16'h0055);end
   // The access right after the last word of a sector.
   if(r[27:26]==0&&cmd!=8'h50)io(0,0,t[20]?'h1f7:t[21]?'h1f2:'h3f6,0);
   rest;i=i+1;
   if(r[29:28]==0)begin io(0,0,'h1f7,0);rest;end
  end end endtask
 // End a transfer whose address has been rewritten: it is not to go on.
 task drop;begin io(0,0,'h3f6,0);if(a.value[3])begin out('h3f6,4);out('h3f6,0);spt=model_40?26:17;hds=4;rest;end end endtask
 initial begin:guard integer was;was=-1;forever begin #40000000;if(round==was)begin $display("FAIL stuck round %0d command %h",round,cmd);$fatal(1);end was=round;end end
 initial begin
  if(!$value$plusargs("rounds=%d",rounds))rounds=1500;
  if(!$value$plusargs("seed=%d",seed))seed=1;
  if(!$value$plusargs("from=%d",from))from=1;if(!$value$plusargs("to=%d",to))to=0;
  cmd=0;repeat(4)@(negedge clk);reset=0;rest;registers;
  for(round=1;round<=rounds;round=round+1)begin
   r=rnd(0);t=rnd(0);fault=r[3:0]<6?r[3:0]:0;slow=r[27:20];media_writable=r[7:4]!=0;
   // The geometry: of the drive, or another.
   if(round%25==0)begin
    if(t[31:30]==0)begin hds=t[3:0]+1;spt=t[15:8];if(t[17:16]==0)spt=t[8];if(t[17:16]==1)spt=255;out('h1f6,8'hb0^{3'b0,1'b1,4'(hds-1)});out('h1f2,spt);start('h91);registers;end
    else begin model_40=t[4];spt=model_40?26:17;hds=4;
     if(t[5])begin out('h3f6,4);out('h3f6,0);end
     else if(t[6])begin @(negedge clk);media_present=0;repeat(9)@(negedge clk);media_present=1;repeat(9)@(negedge clk);end
     else begin @(negedge clk);reset=1;repeat(3)@(negedge clk);reset=0;end
     rest;registers;end
   end
   // An address near a sector, head, cylinder or capacity limit.
   t=rnd(0);
   case(t[1:0])0:s=1;1:s=spt;2:s=spt-1;default:s=t[12:8];endcase
   case(t[3:2])0:h=0;1:h=hds-1;default:h=t[19:16]%hds;endcase
   n=((model_40?83720:41820)/(spt?spt:1))/hds;
   case(t[6:4])0:c=0;1,2:c=n-1;3:c=n;4:c=255;5:c=t[31:16];default:c=t[31:16]%(n+1);endcase
   if(t[7]&&t[15:13]==0)case(t[9:8])0:s=0;1:s=spt+1;2:h=hds;default:h=h|64;endcase
   t=rnd(0);
   out('h1f1,t[31:24]);out('h1f2,t[1:0]==0?1:t[1:0]==1?2:t[4:2]);out('h1f3,s);out('h1f4,c);out('h1f5,c>>8);out('h1f6,8'ha0|h);
   if(t[9:5]==0)out('h1f2,0);
   case(t[13:10])
    0,1:start(8'h20|t[14]);2,3:start(8'h30|t[14]);4:start(8'h22|t[14]);5:start(8'h32|t[14]);6,7:start(8'h40|t[14]);
    8:begin if(t[15])out('h1f2,spt);start('h50);end
    9:start(8'h70|t[17:14]);10:start(8'h10|t[17:14]);11:start('h90);12:start(t[25:18]);
    13:begin drop;out('h1f6,8'hb0|h);start(t[14]?8'h90:8'h20);registers;out('h1f6,8'ha0|h);rest;end
    // Any port.
    14:begin drop;io(t[14],t[15],t[31:16]%4?16'h1f0+t[19:16]:16'h3f0+t[19:16],16'h0004);io(1,0,'h3f6,0);rest;registers;end
    15:begin out('h3f6,2);start('h20);registers;out('h3f6,0);rest;end
   endcase
   registers;
   if(t[31:27]==0&&a.value[3])begin
    // The image goes away in the data phase.
    @(negedge clk);media_present=0;repeat(100)@(negedge clk);rest;media_present=1;repeat(3)@(negedge clk);rest;registers;model_40=b.d.dut.configured_40;spt=model_40?26:17;hds=4;
   end else if(t[31:27]==1&&a.value[3])begin for(n=0;n<t[26:20];n=n+1)io(cmd[7:4]==3||cmd==8'h50,1,'h1f0,16'(n));
    if(t[19])begin out('h3f6,4);out('h3f6,0);spt=model_40?26:17;hds=4;end rest;registers;end
   else if(t[31:27]==2&&cmd[7:1]==7'h10&&a.value[3])begin
    // SRST with the image at work.
    out('h1f7,cmd);wait(a.active&&b.active);out('h3f6,4);repeat(t[26:20])@(negedge clk);out('h3f6,0);rest;registers;spt=model_40?26:17;hds=4;end
   else begin data(t[31:29]==7?300:6);registers;end
  end
  $display("PASS fixed disk: %0d commands (%0d refused or failed), %0d words, %0d blocks, %0d comparisons equal; longest wait of an access %0d clocks",
   commands,failures,words,a.requests,same,b.longest);$finish;
 end
endmodule
