// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// pcs286_wd37c65_floppy with DRIVE_EVENTS=1 beside the one with 0, on the same
// host, DMA channel and disk (slow_fdc_side of tests/slow_fdc_diff_tb.sv): in
// every clock each output of one has to be that of the other, so its answers
// and its times are the same. And what drive_motor and drive_step say: the
// motor output, and one pulse for each cylinder, in both directions, in a
// RECALIBRATE, with an empty drive, and none in a FORMAT, a read or a write.
`timescale 1ns/1ps
module floppy_drive_events_tb;
 localparam integer TICK=48,MS=1000*TICK;
 reg clk=0;always #5 clk=!clk;reg reset=1;reg present=0;
 slow_fdc_side #(.ENGINE(0),.TICK(TICK)) a(.clk(clk),.reset(reset),.storm(1'b0),.present(present),.m720(1'b0),.writable(1'b1),.bad_address(21'b0),.bad(1'b0),.media_delay(20));
 wire idle,done,irq,dreq,transfer,ddone,mv,mw,mrr,motor,step;wire [7:0] rdata,dread,mwd;wire [20:0] ma;
 pcs286_wd37c65_floppy #(.CLOCK_HZ(TICK*1_000_000),.MEDIA_TIMEOUT_CLOCKS(4_000_000),.DRIVE_EVENTS(1)) dut(.clk(clk),.reset(reset),
  .access(a.access&&a.idle),.writing(a.writing),.address(a.address),.wdata(a.wdata),.idle(idle),.done(done),.rdata(rdata),.irq(irq),.dreq(dreq),.transfer(transfer),
  .dack_valid(a.dack),.dack_type(a.dtype),.dack_wdata(a.dbyte),.dack_done(ddone),.dack_rdata(dread),.dack_end(a.dend),.dack_tc(a.dtc),
  .media_present(present),.media_720(1'b0),.media_writable(1'b1),
  .media_valid(mv),.media_ready(a.mr),.media_address(ma),.media_write(mw),.media_wdata(mwd),
  .media_rsp_valid(a.mrv),.media_rsp_ready(mrr),.media_rdata(a.mrd),.media_error(a.me),.drive_motor(motor),.drive_step(step));
 defparam dut.fdc.MISSING_MARK_CLOCKS=400_000;
 integer compared=0,steps=0,moves=0,changes=0;reg motor_q=0;
 // Each pulse beside a movement of the head, at most three clocks away.
 reg [7:0] head_q=0;integer ahead=0,since=0,heads=0;
 always @(posedge clk)begin
  head_q<=dut.fdc.head_pos[0];
  if(reset)begin ahead=0;since=0;end else begin
   if(dut.fdc.head_pos[0]!=head_q)begin ahead=ahead+1;heads=heads+1;end
   if(step)ahead=ahead-1;
   since=ahead==0?0:since+1;
   if(since>3)$fatal(1,"FAIL drive events: a pulse and the head apart at %0t",$time);
  end
 end
 wire [45:0] here={idle,done,irq,dreq,transfer,ddone,mv,mw,mrr,rdata,ma[20:0],dread};
 wire [45:0] there={a.idle,a.done,a.irq,a.dreq,a.m.dut.transfer,a.ddone,a.mv,a.mw,a.mrr,a.rdata,a.ma,a.dread};
 always @(posedge clk)if(!reset)begin
  if(here!==there||(mv&&mwd!==a.mwd))$fatal(1,"FAIL drive events: another answer at %0t: %h %h",$time,here,there);
  if(a.m.dut.drive_motor!==1'b0||a.m.dut.drive_step!==1'b0)$fatal(1,"FAIL drive events: events with 0");
  compared=compared+1;motor_q<=motor;if(motor!=motor_q)changes=changes+1;if(step)steps=steps+1;
 end
 task expect_steps(input integer n);begin
  repeat(2*MS)@(negedge clk);
  if(steps!=n)$fatal(1,"FAIL drive events: %0d steps, wanted %0d",steps,n);moves=moves+1;steps=0;
 end endtask
 task expect_motor(input on);begin
  repeat(10)@(negedge clk);if(motor!==on)$fatal(1,"FAIL drive events: motor %b",motor);
 end endtask
 task moved(input integer n);begin a.wait_irq(200*MS);a.sense;expect_steps(n);end endtask
 task seek(input [7:0] cylinder,input integer n);begin a.command({8'h0f,8'h00,cylinder},3,1,0);moved(n);end endtask
 task sector(input [7:0] code,r);begin
  a.dma(code[2:0]==3'd5?2'b10:2'b01,512,0);a.command({code,8'h00,8'h03,8'h00,r,8'h02,r,8'h1b,8'hff},9,0,0);expect_steps(0);
 end endtask
 integer empty;
 initial begin
  repeat(5)@(negedge clk);reset=0;repeat(200)@(negedge clk);
  a.wr(7,0);expect_motor(0);a.wr(2,8'h0c);a.wait_irq(4*MS);repeat(4)a.sense;expect_motor(0);a.wr(2,8'h1c);expect_motor(1);
  a.wr(2,8'h0c);expect_motor(0);a.wr(2,8'h2d);expect_motor(0);a.wr(2,8'h1c);expect_motor(1);
  a.command(24'h03ff02,3,1,0);
  // Empty drive: it steps until it finds track 0 or gives up.
  a.command(16'h0700,2,1,0);a.wait_irq(200*MS);a.sense;repeat(2*MS)@(negedge clk);empty=steps;steps=0;
  if(empty>80)$fatal(1,"FAIL drive events: %0d steps of an empty drive",empty);
  seek(2,2);seek(0,2);
  present=1;repeat(300)@(negedge clk);
  seek(1,1);seek(5,4);seek(5,0);seek(3,2);seek(0,3);seek(12,12);
  a.command(16'h0700,2,1,0);moved(12);
  a.command(16'h0700,2,1,0);moved(0);
  // Another step rate, and the clock of 250 kbit/s.
  a.command(24'h03df02,3,1,0);seek(4,4);a.wr(7,2);seek(1,3);a.wr(7,0);a.command(24'h03ff02,3,1,0);
  seek(3,2);
  sector(8'h46,3);sector(8'h45,3);sector(8'h46,3);
  a.dma(2'b10,8,0);a.command(48'h4d0002025455,6,0,0);expect_steps(0);
  a.wr(2,8'h0c);expect_motor(0);
  $display("PASS drive events: %0d clocks with the same outputs, %0d moves with their steps, %0d head movements, %0d in the empty drive, motor changed %0d times",compared,moves,heads,empty,changes);
  $finish;
 end
endmodule
