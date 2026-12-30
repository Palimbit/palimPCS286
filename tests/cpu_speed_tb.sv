// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). HISPEED and IOHALFSP from the keyboard controller P2, whole system.
`timescale 1ns/1ps
// A real-mode guest writes P2 with the keyboard controller command 84h as
// BIOS 1.42 does for its speed setting (P2 bits 1-0 = CMOS 93h bits 5-4,
// F000:43BE; values 12/12, 12/6, 6/6, table at F000:27C2) and then runs a
// loop of port 61h reads and NOPs. In each setting, and before any P2 write
// (P2 FFh after reset, GC101 p.6: HISPEED low), the bench counts the
// processor clock enables the CPU gets, apart for I/O bus cycles and the
// rest, against the full-speed enables (GC101/GC102 data sheet pp.6, 7, 21):
// - 12/12 (HISPEED high, IOHALFSP low): every enable;
// - 12/6 (HISPEED and IOHALFSP high): every enable outside I/O cycles, every
//   second one during them;
// - 6/6 (HISPEED low): every second enable.
// It also counts the wait states of every I/O cycle, in processor clocks:
// four for a byte (GC101 p.2), ten for a word of a device of 8 bits (two such
// byte cycles), in every setting.
module cpu_speed_tb;
 parameter integer MODE=0;
 reg clk=0;always #5 clk=~clk;reg reset=1;reg [1:0] divider=0;
 always @(posedge clk)if(reset)divider<=0;else divider<=divider+1'b1;
 wire cpu_ce=divider==0,service_tick=divider[0],pit_tick=0,rtc_tick=0;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire video_awake; // PVGA1A awake (102h bit 0)
 // No host mouse movement (pcs286_system MOUSE_ENABLE=0).
 wire mouse_event=1'b0;wire [2:0] mouse_buttons=3'b0;wire [8:0] mouse_dx=9'b0,mouse_dy=9'b0;
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high; wire drive_motor,drive_step,io_write_taken;
 pcs286_system #(.MODE(MODE),.IO_HOLES_FF(1),.GUEST_SAFE(1),.FDC_ENABLE(0)) system(.serial_in(5'h1f),.serial_out(),.ram_mib(3'd2),.drq1(1'b0),.dack1_valid(),.dack1_type(),.dack1_wdata(),.dack1_done(1'b0),.dack1_rdata(8'hff),.pc_speaker(),.external_rtc_nmi_mask(1'b0),.external_rtc_calendar_error(1'b0),.cpu_stop_debug(),.bus_debug(),.cpu_debug(),.diagnostic(),.fdc_media_720(1'b0),.fdc_media_present(1'b0),.fdc_media_valid(),.fdc_media_ready(1'b0),.fdc_media_address(),
  .fdc_media_rsp_valid(1'b0),.fdc_media_rsp_ready(),.fdc_media_rdata(8'b0),.fdc_media_error(1'b0),.fdc_media_writable(1'b0),.fdc_media_write(),.fdc_media_wdata(),.external_irq(16'b0),.external_nmi(1'b0),
  .vga_io_valid(),.vga_io_write(),.vga_io_word(),.vga_io_port(),.vga_io_wdata(),.vga_io_ready(1'b0),.vga_io_rsp_valid(1'b0),.vga_io_rsp_ready(),.vga_io_rdata(16'b0),.vga_io_error(2'b0),
  .key_valid(1'b0),.key_ready(),.key_data(8'b0),.dev_valid(1'b0),.dev_ready(),.dev_channel(3'd0),.dev_to_memory(1'b0),.dev_wdata(16'b0),.dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),
  .cpu_halted(),.cpu_failed(),.cpu_ip(),.a20_enabled(),.nmi_masked(),.rtc_calendar_error(),.cpu_reset_count(),.refresh_granted(),.refresh_detect(),.*);
 reg [7:0] latency=0;reg stalls=0,fail_enable=0;reg [23:0] fail_offset=0;wire [31:0] requests,writes;byte_backend #(.RAM_MIB(2)) mem(.*);
 integer waits=0,k;
 integer full_io,full_other,got_io,got_other,pairs_all,pairs_io;reg counting=0,prev_pass=0,prev_io=0;
 wire io=system.io_bus_cycle;
 wire pass=system.board_cpu_ce;
 always @(posedge clk)if(!reset)begin
  if(system.cpu_failed||system.fault||system.shutdown||system.host_failure||system.overrun)$fatal(1,"SPEED CPU fault IP%h",system.ip);
  if(pass&&!cpu_ce)$fatal(1,"SPEED: a CPU enable without a full-speed one");
  if(counting&&cpu_ce)begin
   if(io)begin full_io=full_io+1;if(pass)got_io=got_io+1;end
   else begin full_other=full_other+1;if(pass)got_other=got_other+1;end
   if(pass&&prev_pass)begin pairs_all=pairs_all+1;if(io&&prev_io)pairs_io=pairs_io+1;end
   prev_pass=pass;prev_io=io;
  end
 end
 // Tc of an I/O cycle, and its time in full-speed clocks.
 integer tc=0,span=0,bytes=0,words=0,span_byte=0,span_word=0;
 wire io_cycle=system.bus_valid&&(system.kind==3||system.kind==4);
 always @(posedge clk)if(!reset&&io_cycle)begin
  if(cpu_ce)span=span+1;
  if(pass&&system.phase==1)begin tc=0;if(cpu_ce)span=1;end
  if(pass&&system.phase==2)begin
   tc=tc+1;
   if(system.ready)begin
    if(tc!=(system.be==3?11:5))$fatal(1,"SPEED I/O cycle with %0d wait states, enables %b",tc-1,system.be);
    if(system.be==3)begin words=words+1;span_word=span;end else begin bytes=bytes+1;span_byte=span;end
   end
  end
 end
 // Settings: 0 every enable; 1 I/O cycles halved (no two enables in a row
 // within an I/O cycle, some held, every other enable passes); 2 the whole
 // clock halved (no two enables in a row, half of them within rounding).
 task window(input integer marker,input [95:0] name,input integer setting);
  begin
   while(mem.ram['h10400+marker]!==8'h01)@(posedge clk);
   repeat(200)@(posedge clk);
   full_io=0;full_other=0;got_io=0;got_other=0;pairs_all=0;pairs_io=0;prev_pass=0;prev_io=0;counting=1;
   repeat(6000)@(posedge clk);counting=0;
   if(full_io<40||full_other<400)$fatal(1,"SPEED %0s: too few cycles io%0d other%0d",name,full_io,full_other);
   case(setting)
    0:if(got_io!=full_io||got_other!=full_other)$fatal(1,"SPEED %0s: enables held",name);
    1:if(got_other!=full_other||pairs_io!=0||got_io==full_io)$fatal(1,"SPEED %0s: I/O not halved or other held",name);
    default:if(pairs_all!=0||(got_io+got_other)*2<full_io+full_other-2||(got_io+got_other)*2>full_io+full_other+2)
     $fatal(1,"SPEED %0s: clock not halved",name);
   endcase
   // Ts and Tc: 6 and 12 clocks at 12/12, twice that at 12/6 and 6/6. The clock
   // is halved from the clock after Ts on, so 12/6 may be one short.
   if(bytes<10||words<10||(setting==0?(span_byte!=6||span_word!=12):(span_byte<11||span_byte>12||span_word<23||span_word>24)))
    $fatal(1,"SPEED %0s: %0d bytes of %0d clocks, %0d words of %0d",name,bytes,span_byte,words,span_word);
   $display("SPEED %0s: I/O byte %0d clocks, word %0d",name,span_byte,span_word);bytes=0;words=0;
   $display("SPEED %0s: I/O %0d of %0d, other %0d of %0d, consecutive %0d",name,got_io,full_io,got_other,full_other,pairs_all);
  end
 endtask
 initial begin
  if(!$value$plusargs("waits=%d",waits))$fatal(1,"Missing arguments");
  latency=8'(waits);stalls=waits!=0;repeat(5)@(negedge clk);reset=0;
  window(0,"reset",2);
  window(1,"12/12",0);
  window(2,"12/6",1);
  window(3,"6/6",2);
  window(4,"12/12 again",0);
  wait(system.halted);
  $display("PASS SPEED MODE%0d waits%0d: P2 FFh, 12/12, 12/6, 6/6 and 12/12 again as the GC101 data sheet gives",MODE,waits);$finish;
 end
 initial begin #40000000;$fatal(1,"SPEED watchdog IP%h",system.ip);end
endmodule
