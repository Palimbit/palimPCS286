// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// pcs286_mister_bios with pcs286_mister_dsp_program: the two lengths of the
// boot ROM, 131,072 bytes and 135,168 with the program of the sound card, and
// everything that has to be refused: other lengths, a load cut half way, a byte
// out of its place, another file. The bytes come as close together as
// pcs286_mister_dsp_program allows. The words of the BIOS and the bytes of the
// program that come out are compared with what went in, and nothing may come
// out in a load of another index.
`timescale 1ns/1ps
module mister_bios_loader_tb;
 reg host_clk=0,clk=0;always #17.857 host_clk=~host_clk;always #10.417 clk=~clk;
 reg download=0,wr=0;reg [15:0] index=0;reg [26:0] addr=0;reg [7:0] dout=0;
 wire ready,failed,bios_write,pw,pv,w,v;wire [15:0] word,data;wire [11:0] pa,a;wire [7:0] pd,d;
 pcs286_mister_bios dut(.clk(host_clk),.ioctl_download(download),.ioctl_wr(wr),.ioctl_index(index),.ioctl_addr(addr),.ioctl_dout(dout),
  .ready(ready),.failed(failed),.bios_write(bios_write),.bios_word(word),.bios_data(data),
  .program_write(pw),.program_address(pa),.program_data(pd),.program_valid(pv));
 pcs286_mister_dsp_program crossing(.host_clk(host_clk),.host_write(pw),.host_address(pa),.host_data(pd),.host_valid(pv),
  .clk(clk),.write(w),.address(a),.data(d),.valid(v));
 reg [7:0] salt=0;
 function [7:0] value(input integer n,input [7:0] s);value=n[7:0]^n[15:8]*8'd3^n[17:16]^s;endfunction
 integer words=0,bytes=0,wrong=0,cases=0,early=0;
 always @(posedge host_clk)if(bios_write)begin
  if(word!=words[15:0]||data!={value(2*words+1,salt),value(2*words,salt)})wrong=wrong+1;
  words=words+1;
 end
 always @(posedge clk)begin
  if(w)begin if(a!=bytes[11:0]||d!=value(131072+bytes,salt))wrong=wrong+1;if(v)early=early+1;bytes=bytes+1;end
  if(download&&v&&words!=0&&index==0)early=early+1;
 end
 // count bytes; skip: the address of that byte is one too many.
 task load(input [15:0] which,input integer count,skip,input accept,program_there);
  integer i;reg was_ready;
  begin
   was_ready=ready;words=0;bytes=0;salt=salt+8'd37;index=which;
   @(negedge host_clk);download=1;repeat(6)@(negedge host_clk);
   for(i=0;i<count;i=i+1)begin
    addr=i+(i==skip);dout=value(i,salt);wr=1;@(negedge host_clk);wr=0;repeat(3)@(negedge host_clk);
   end
   if(which==0&&(ready||pv))$fatal(1,"Ready during a load");
   download=0;repeat(12)@(negedge host_clk);
   if(which!=0)begin
    if(ready!=was_ready||words!=0||bytes!=0)$fatal(1,"Another file moved the loader");
   end else begin
    if(ready!=accept||failed==accept||v!=(accept&&program_there))$fatal(1,"%0d bytes, skip %0d: ready %b failed %b program %b",count,skip,ready,failed,v);
    if(accept&&(words!=65536||bytes!=(program_there?4096:0)))$fatal(1,"%0d bytes: %0d words, %0d of the program",count,words,bytes);
   end
   if(wrong!=0||early!=0)$fatal(1,"%0d bytes: %0d wrong, %0d with the program valid too soon",count,wrong,early);
   cases=cases+1;
  end
 endtask
 initial begin
  repeat(5)@(negedge host_clk);
  if(ready||failed||v)$fatal(1,"Ready with no file");
  load(0,0,-1,0,0);
  load(0,131072,-1,1,0);
  load(0,135168,-1,1,1);
  // The program of the file before does not stay for one without it.
  load(0,131072,-1,1,0);
  load(16'h0040,300,-1,0,0);
  load(0,131071,-1,0,0);load(0,131073,-1,0,0);
  load(0,133120,-1,0,0);
  load(0,135167,-1,0,0);load(0,135169,-1,0,0);
  // Cut half way, in the BIOS and in the program, and then a good one.
  load(0,65536,-1,0,0);load(0,135168,-1,1,1);
  load(0,132000,-1,0,0);load(0,131072,-1,1,0);
  // A byte out of its place.
  load(0,131072,70001,0,0);load(0,135168,133000,0,0);
  load(0,135168,-1,1,1);
  $display("PASS MiSTer ROM loader: %0d loads, 131072 and 135168 bytes accepted",cases);$finish;
 end
endmodule
