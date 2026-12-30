// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Authored board bench with an 80287
// (pcs286_system NPX_PRESENT=1); board wiring from cpu_rep_irq_tb. The program
// is tools/npx_programs.py; tools/test_npx_present.py runs it.
`timescale 1ns/1ps
module npx_present_tb;
 parameter integer MODE=3;
 reg clk=0;always #5 clk=~clk;
 reg reset=1;reg [1:0] divider=0;always @(posedge clk)if(reset)divider<=0;else divider<=divider+1'b1;
 // One processor clock every four board clocks: the ratio palim80287 needs.
 wire cpu_ce=divider==0,service_tick=divider[0],pit_tick=0,rtc_tick=0;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire cpu_halted,cpu_failed;wire [15:0] cpu_ip;
 wire video_awake;
 wire mouse_event=1'b0;wire [2:0] mouse_buttons=3'b0;wire [8:0] mouse_dx=9'b0,mouse_dy=9'b0;
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high; wire drive_motor,drive_step,io_write_taken;
 pcs286_system #(.MODE(MODE),.IO_HOLES_FF(1),.NPX_PRESENT(1)) system(.serial_in(5'h1f),.serial_out(),.ram_mib(3'd2),.drq1(1'b0),.dack1_valid(),.dack1_type(),.dack1_wdata(),.dack1_done(1'b0),.dack1_rdata(8'hff),.pc_speaker(),.external_rtc_nmi_mask(1'b0),.external_rtc_calendar_error(1'b0),.cpu_stop_debug(),.bus_debug(),.cpu_debug(),.diagnostic(),.fdc_media_720(1'b0),.fdc_media_present(1'b0),.fdc_media_valid(),.fdc_media_ready(1'b0),.fdc_media_address(),
  .fdc_media_rsp_valid(1'b0),.fdc_media_rsp_ready(),.fdc_media_rdata(8'b0),.fdc_media_error(1'b0),.fdc_media_writable(1'b0),.fdc_media_write(),.fdc_media_wdata(),.clk(clk),.reset(reset),.cpu_ce(cpu_ce),.service_tick(service_tick),.pit_tick(pit_tick),.rtc_tick(rtc_tick),
  .external_irq(16'b0),.external_nmi(1'b0),.vga_io_valid(),.vga_io_write(),.vga_io_word(),.vga_io_port(),.vga_io_wdata(),
  .vga_io_ready(1'b0),.vga_io_rsp_valid(1'b0),.vga_io_rsp_ready(),.vga_io_rdata(16'b0),.vga_io_error(2'b0),
  .key_valid(1'b0),.key_ready(),.key_data(8'b0),.dev_valid(1'b0),.dev_ready(),.dev_channel(3'b0),.dev_to_memory(1'b0),.dev_wdata(16'b0),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),.a20_enabled(),.nmi_masked(),.rtc_calendar_error(),
  .cpu_reset_count(),.refresh_granted(),.refresh_detect(),.*);
 reg [7:0] latency=0;reg stalls=0,fail_enable=0;reg [23:0] fail_offset=0;wire [31:0] requests,writes;
 byte_backend #(.RAM_MIB(2)) memory(.*);
 integer waits=0,words=0,irq_count=0,vector75=0,latch_sets=0,busy_waits=0,i;
 integer data=0,cw=0,sw_sum=0,sw_masked=0,sw_isr=0,sw_reset=0,count=0,marker=0,sum=0,inf=0,after=0,expected_words=0;
 reg peack_q=1,latch_q=0,fault=0;
 always @(posedge clk)if(!reset)begin
  peack_q<=system.npx_peack_n;latch_q<=system.npx.socket.busy_latch;
  if(peack_q&&!system.npx_peack_n)words=words+1;
  if(!latch_q&&system.npx.socket.busy_latch)latch_sets=latch_sets+1;
  if(system.npx.socket.busy_latch&&system.npx.socket.npx_busy_n&&system.board_cpu_ce)busy_waits=busy_waits+1;
  if(system.npx.socket.coprocessor.protocol_fault)fault=1;
  if(system.inta_valid&&system.inta_phase&&system.inta_ready&&system.board_cpu_ce)begin
   irq_count=irq_count+1;if(system.vector==8'h75)vector75=vector75+1;
  end
 end
 function automatic [15:0] word(input integer a);word={memory.ram[data+a+1],memory.ram[data+a]};endfunction
 function automatic [63:0] qword(input integer a);integer k;begin qword=0;for(k=7;k>=0;k=k-1)qword={qword[55:0],memory.ram[data+a+k]};end endfunction
 initial begin
  if(!$value$plusargs("waits=%d",waits)||!$value$plusargs("data=%d",data)||!$value$plusargs("cw=%d",cw)||
     !$value$plusargs("sw_sum=%d",sw_sum)||!$value$plusargs("sw_masked=%d",sw_masked)||!$value$plusargs("sw_isr=%d",sw_isr)||
     !$value$plusargs("sw_reset=%d",sw_reset)||!$value$plusargs("count=%d",count)||!$value$plusargs("marker=%d",marker)||
     !$value$plusargs("sum=%d",sum)||!$value$plusargs("inf=%d",inf)||!$value$plusargs("after=%d",after)||
     !$value$plusargs("words=%d",expected_words))$fatal(1,"Configuration");
  latency=waits;stalls=waits!=0;
  repeat(5)@(negedge clk);reset=0;wait(cpu_halted||cpu_failed);repeat(64)@(negedge clk);
  $display("observed: CW %h SW %h/%h/%h/%h sum %h inf %h after %h handler %0d INTA %0d (75h %0d) latch sets %0d held %0d PEACK# %0d",
   word(cw),word(sw_sum),word(sw_masked),word(sw_isr),word(sw_reset),qword(sum),qword(inf),qword(after),
   memory.ram[data+count],irq_count,vector75,latch_sets,busy_waits,words);
  if(cpu_failed||memory.ram[data+marker]!=8'hcc)$fatal(1,"FATAL: program did not end: failed %0d IP %h marker %h",cpu_failed,cpu_ip,memory.ram[data+marker]);
  // FNINIT control word: bit 7 is not checked (palim80287#1).
  if((word(cw)&16'hff7f)!=16'h037f)$fatal(1,"FATAL: FNSTCW after FNINIT %h",word(cw));
  if(qword(sum)!=64'h400e000000000000)$fatal(1,"FATAL: FLD/FADD/FSTP 1.5+2.25 gave %h",qword(sum));
  if((word(sw_sum)&16'hb8bf)!=0)$fatal(1,"FATAL: FNSTSW AX after the sum %h",word(sw_sum));
  if(qword(inf)!=64'h7ff0000000000000)$fatal(1,"FATAL: masked zero divide stored %h",qword(inf));
  if((word(sw_masked)&16'h80bf)!=16'h0004)$fatal(1,"FATAL: FNSTSW AX after the masked zero divide %h",word(sw_masked));
  if((word(sw_isr)&16'h00bf)!=16'h0084)$fatal(1,"FATAL: FNSTSW AX in the IRQ13 handler %h",word(sw_isr));
  if((word(sw_reset)&16'hb8bf)!=0)$fatal(1,"FATAL: FNSTSW AX after OUT F1h and FNINIT %h",word(sw_reset));
  if(qword(after)!=64'h3ff8000000000000)$fatal(1,"FATAL: FLD/FSTP after OUT F1h gave %h",qword(after));
  if(memory.ram[data+count]!=1||irq_count!=1||vector75!=1)$fatal(1,"FATAL: IRQ13 handler ran %0d times, %0d INTA, %0d with vector 75h",memory.ram[data+count],irq_count,vector75);
  if(latch_sets!=1||busy_waits==0)$fatal(1,"FATAL: busy latch set %0d times, held /BUSY286 for %0d processor clocks",latch_sets,busy_waits);
  if(system.npx.socket.busy_latch||system.npx_irq13)$fatal(1,"FATAL: busy latch or IRQ13 still set after OUT F0h");
  if(words!=expected_words)$fatal(1,"FATAL: %0d data channel transfers (PEACK#), expected %0d",words,expected_words);
  if(fault)$fatal(1,"FATAL: palim80287 protocol fault");
  if(system.regs[79:64]!=16'h0800)$fatal(1,"FATAL: SP %h",system.regs[79:64]);
  $display("PASS NPX present: MODE%0d waits%0d, FNINIT/FNSTCW, FLD+FADD+FSTP m64, FNSTSW AX, masked ZE without IRQ13, unmasked ZE: latch held /BUSY286 %0d processor clocks, one IRQ13 (vector 75h), OUT F0h cleared it, OUT F1h reset, %0d PEACK# transfers",
   MODE,waits,busy_waits,words);
  $finish;
 end
 initial begin #20000000;$fatal(1,"FATAL: watchdog: IP %h marker %h IRQ %0d latch %0d words %0d",cpu_ip,memory.ram[data+marker],irq_count,system.npx.socket.busy_latch,words);end
endmodule
