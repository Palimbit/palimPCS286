// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Diagnostic only (pcs286_system DIAG_RESET, off by default): a recorder of
// CPU-only resets. At the start of every CPU reset it notes the cause
// (shutdown, RC), the CPU state (CS, IP, the opcode of the last instruction
// started, PE, halted) and what the guest last wrote to CMOS 0Fh, 64h and
// 60h, and the 8042 system flag it last read. When BIOS 1.42 then takes its
// cold path after a CPU reset (F000:8002 to 80B7; detected as CS base
// F0000h with IP 80B9h, after XOR CX,CX at 80B7: a far jump at 80B3 leaves IP
// at 80B7 too),
// the record of that reset and of the one before freeze until the board
// reset. Read-only at ports 2E0h-2EFh:
//  0 A5h when frozen        1 cause: bit 0 shutdown, 1 RC, 2 PE, 3 system
//    flag last read before the reset, 5 system flag the BIOS read after it,
//    7 halted
//  2-3 CS  4-5 IP           6 opcode of the last instruction started
//  7 last write to CMOS 0Fh (index from 70h, bit 7 ignored)
//  8 last write to 64h      9 last write to 60h (both before the reset)
//  10 CMOS 0Fh as the BIOS read it after the reset
//  11 CPU resets, low byte  12 cause of the reset before
//  13 CMOS 0Fh write before that reset   14-15 IP of the reset before
module pcs286_diag_reset(
 input wire clk,reset,cpu_reset,shutdown,rc,pe,halted,
 input wire [15:0] cs,ip,input wire [23:0] csbase,input wire [7:0] opcode,input wire [31:0] reset_count,
 // byte I/O channel: snoop
 input wire io_valid,io_ready,io_write,input wire [15:0] io_port,io_wdata,
 input wire io_rsp_valid,io_rsp_ready,input wire [15:0] io_rdata,
 // the recorder's own ports
 input wire sel,output wire ready,output reg rsp_valid=0,input wire rsp_ready,output reg [7:0] rdata=0
);
 reg [6:0] index=0;reg [7:0] cmos0f=0,cmd64=0,data60=0,read0f=0;reg sys_flag=0;
 reg [15:0] read_port=0;reg read_pending=0;
 reg [7:0] cause=0,code=0,op=0,pcause=0,pcode=0,rcmd=0,rdat=0;reg [15:0] rcs=0,rip=0,pip=0;
 reg frozen=0,cpu_reset_q=0;reg [7:0] f[0:15];
 integer i;
 assign ready=!rsp_valid;
 always @(posedge clk)begin
  if(reset)begin
   index<=0;cmos0f<=0;cmd64<=0;data60<=0;read0f<=0;sys_flag<=0;read_port<=0;read_pending<=0;
   cause<=0;code<=0;op<=0;pcause<=0;pcode<=0;rcmd<=0;rdat<=0;rcs<=0;rip<=0;pip<=0;frozen<=0;cpu_reset_q<=0;rsp_valid<=0;rdata<=0;
   for(i=0;i<16;i=i+1)f[i]<=0;
  end else begin
   cpu_reset_q<=cpu_reset;
   if(io_valid&&io_ready)begin
    if(io_write)begin
     if(io_port==16'h70)index<=io_wdata[6:0];
     if(io_port==16'h71&&index==7'h0f)cmos0f<=io_wdata[7:0];
     if(io_port==16'h64)cmd64<=io_wdata[7:0];
     if(io_port==16'h60)data60<=io_wdata[7:0];
    end else begin read_port<=io_port;read_pending<=1;end
   end
   if(io_rsp_valid&&io_rsp_ready&&read_pending)begin
    read_pending<=0;
    if(read_port==16'h64)sys_flag<=io_rdata[2];
    if(read_port==16'h71&&index==7'h0f)read0f<=io_rdata[7:0];
   end
   if(cpu_reset&&!cpu_reset_q)begin
    pcause<=cause;pcode<=code;pip<=rip;
    cause<={halted,3'b0,sys_flag,pe,rc,shutdown};code<=cmos0f;op<=opcode;rcs<=cs;rip<=ip;rcmd<=cmd64;rdat<=data60;
   end
   if(!frozen&&reset_count!=0&&!cpu_reset&&csbase==24'h0f0000&&ip==16'h80b9)begin
    frozen<=1;
    f[0]<=8'ha5;f[1]<=cause|{2'b0,sys_flag,5'b0};f[2]<=rcs[7:0];f[3]<=rcs[15:8];f[4]<=rip[7:0];f[5]<=rip[15:8];f[6]<=op;f[7]<=code;
    f[8]<=rcmd;f[9]<=rdat;f[10]<=read0f;f[11]<=reset_count[7:0];f[12]<=pcause;f[13]<=pcode;f[14]<=pip[7:0];f[15]<=pip[15:8];
   end
   if(sel&&io_valid&&ready)begin rsp_valid<=1;rdata<=io_write?8'h00:f[io_port[3:0]];end
   else if(rsp_valid&&rsp_ready)rsp_valid<=0;
  end
 end
endmodule
