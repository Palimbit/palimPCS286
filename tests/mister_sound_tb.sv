// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The Sound Blaster Pro 2 of the MiSTer build behind the processor, with the
// machine's DMA and interrupt controllers: tests/sidi_sound_boot.asm (BENCH)
// finds the card and plays a block through DMA channel 1 in auto-initialize
// mode, counting the interrupts. The DSP program is the user's file, given
// at run time (+dsp, one hexadecimal byte a line) and written through the
// loader's crossing as the board does; nothing of it is in this
// repository. The bench looks at the bytes that reach the card's two DAC
// channels, at both audio outputs, at the interrupt line and at what goes on
// to the other devices of the external I/O channel. It is tests/sidi_sound_tb.sv
// with 16-bit samples in place of the pins.
`timescale 1ns/1ps
module mister_sound_tb #(parameter IRQ=5);
 reg clk=0;always #5 clk=~clk;
 reg reset=1;reg [1:0] divider=0;always @(posedge clk)if(reset)divider<=0;else divider<=divider+1'b1;
 reg [5:0] pit_divider=0;always @(posedge clk)pit_divider<=pit_divider==39?6'd0:pit_divider+1'b1;
 wire cpu_ce=divider==0,service_tick=divider[0],pit_tick=pit_divider==0,rtc_tick=0;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire cpu_halted,cpu_failed;wire [15:0] cpu_ip;
 wire pc_valid,pc_write,pc_word,pc_ready,pc_rsp_valid,pc_rsp_ready;wire [15:0] pc_port,pc_wdata,pc_rdata;wire [1:0] pc_error;
 wire next_valid,next_rsp_ready,drq,dack,done,irq;wire [1:0] dack_type;wire [7:0] dack_out,dack_in;
 wire signed [15:0] audio_left,audio_right;
 // The loader's clock, 28 MHz to the 48 of the machine.
 reg host_clk=0;always #8.571 host_clk=~host_clk;
 reg host_write=0,host_valid=0;reg [11:0] host_address=0;wire program_write,program_valid;wire [11:0] program_address;wire [7:0] program_data;
 reg next_rsp_valid=0;reg [15:0] next_port=0;
 reg [7:0] image[0:4095];
 integer next_count=0,card_seen_next=0,p,c;reg blaster=1,fm=1,want;
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high; wire drive_motor,drive_step,io_write_taken;
 pcs286_system #(.MODE(3),.GUEST_SAFE(1),.EXTERNAL_AUDIO_ENABLE(2),.EXTERNAL_ATA_ENABLE(1)) system(.serial_in(5'h1f),.serial_out(),.ram_mib(3'd2),
  .drq1(drq),.dack1_valid(dack),.dack1_type(dack_type),.dack1_wdata(dack_out),.dack1_done(done),.dack1_rdata(dack_in),.pc_speaker(),.external_rtc_nmi_mask(1'b0),.external_rtc_calendar_error(1'b0),.cpu_stop_debug(),.bus_debug(),.cpu_debug(),.diagnostic(),.fdc_media_720(1'b0),.fdc_media_present(1'b0),.fdc_media_valid(),.fdc_media_ready(1'b0),.fdc_media_address(),
  .fdc_media_rsp_valid(1'b0),.fdc_media_rsp_ready(),.fdc_media_rdata(8'b0),.fdc_media_error(1'b0),.fdc_media_writable(1'b0),.fdc_media_write(),.fdc_media_wdata(),.clk(clk),.reset(reset),.cpu_ce(cpu_ce),.service_tick(service_tick),.pit_tick(pit_tick),.rtc_tick(rtc_tick),
  .external_irq((16'd0|irq)<<IRQ),.external_nmi(1'b0),.vga_io_valid(pc_valid),.vga_io_write(pc_write),.vga_io_word(pc_word),.vga_io_port(pc_port),.vga_io_wdata(pc_wdata),
  .vga_io_ready(pc_ready),.vga_io_rsp_valid(pc_rsp_valid),.vga_io_rsp_ready(pc_rsp_ready),.vga_io_rdata(pc_rdata),.vga_io_error(pc_error),
  .key_valid(1'b0),.key_ready(),.key_data(8'b0),.mouse_event(1'b0),.mouse_buttons(3'b0),.mouse_dx(9'b0),.mouse_dy(9'b0),
  .dev_valid(1'b0),.dev_ready(),.dev_channel(3'b0),.dev_to_memory(1'b0),.dev_wdata(16'b0),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),.a20_enabled(),.nmi_masked(),.rtc_calendar_error(),
  .cpu_reset_count(),.refresh_granted(),.refresh_detect(),.video_awake(),.*);
 // The next device of the channel answers every port with its low byte + 1.
 pcs286_mister_dsp_program crossing(.host_clk(host_clk),.host_write(host_write),.host_address(host_address),.host_data(image[host_address]),.host_valid(host_valid),
  .clk(clk),.write(program_write),.address(program_address),.data(program_data),.valid(program_valid));
 reg [1:0] volume=2'd1;
 pcs286_mister_sound dut(.clk(clk),.reset(reset),.blaster(blaster),.fm(fm),.io_valid(pc_valid),.io_write(pc_write),.io_port(pc_port),.io_wdata(pc_wdata),
  .io_ready(pc_ready),.io_rsp_valid(pc_rsp_valid),.io_rsp_ready(pc_rsp_ready),.io_rdata(pc_rdata),.io_error(pc_error),
  .next_valid(next_valid),.next_ready(!next_rsp_valid),.next_rsp_valid(next_rsp_valid),.next_rsp_ready(next_rsp_ready),
  .next_rdata({8'h00,next_port[7:0]+8'd1}),.next_error(2'd0),
  .drq(drq),.dack_valid(dack),.dack_type(dack_type),.dack_wdata(dack_out),.dack_done(done),.dack_rdata(dack_in),.irq(irq),
  .program_write(program_write),.program_address(program_address),.program_data(program_data),.program_valid(program_valid),
  .cd_left(16'sd0),.cd_right(16'sd0),.drives(11'sd0),.speaker(1'b0),.volume(volume),.audio_left(audio_left),.audio_right(audio_right));
 always @(posedge clk)begin
  if(next_valid&&!next_rsp_valid)begin next_rsp_valid<=1;next_port<=pc_port;next_count<=next_count+1;
   if(pc_port[15:4]==12'h022||pc_port[15:2]==14'h00e2)card_seen_next<=card_seen_next+1;end
  else if(next_rsp_valid&&next_rsp_ready)next_rsp_valid<=0;
 end
 reg [7:0] latency=0;reg stalls=0,fail_enable=0;reg [23:0] fail_offset=0;wire [31:0] requests,writes;
 byte_backend #(.RAM_MIB(2)) memory(.*);
 // What the card's DAC channels take, the DMA bytes, the interrupts, and the
 // mean of each output in windows of 4096 clk.
 wire [7:0] dac_left=dut.card_slot.dac_left,dac_right=dut.card_slot.dac_right;
 wire [7:0] marker=memory.ram['h13000];
 reg [7:0] left_q=8'h80,right_q=8'h80;reg irq_q=0,dack_q=0;
 integer bytes=0,wrong=0,irqs=0,high_runs=0,low_runs=0,run=0,window=0,ones_l=0,ones_r=0,unknown=0,i;
 integer low_l[0:3],high_l[0:3],low_r[0:3],high_r[0:3],cycles=0;
 reg [1:0] phase_q=0;
 wire [1:0] phase=(marker==8'h10) ? 2'd1 : (marker==8'h11) ? 2'd2 : (marker==8'h12) ? 2'd3 : 2'd0;
 initial for(i=0;i<4;i=i+1)begin low_l[i]=40000;high_l[i]=-40000;low_r[i]=40000;high_r[i]=-40000;end
 always @(posedge clk)if(!reset)begin
  left_q<=dac_left;right_q<=dac_right;irq_q<=irq;dack_q<=dack;
  if(irq&&!irq_q)irqs<=irqs+1;
  if(dack&&!dack_q)begin
   cycles<=cycles+1;
   if(dack_type!=2'b10||(dack_out!=8'he0&&dack_out!=8'h20))wrong<=wrong+1;
  end
  // The DAC: runs of twenty samples at E0h and at 20h, both channels alike.
  if(dac_left!==left_q&&program_valid&&marker!=0)begin
   bytes<=bytes+1;
   if(dac_left==8'he0)high_runs<=high_runs+1;else if(dac_left==8'h20)low_runs<=low_runs+1;else if(marker==8'h10||marker==8'h11)wrong<=wrong+1;
  end
  if(dac_left!==dac_right)wrong<=wrong+1;
  if(^{audio_left,audio_right}===1'bx&&marker!=0)unknown<=unknown+1;
  if(window==4095)begin
   window<=0;ones_l<=0;ones_r<=0;
   if(ones_l/4095<low_l[phase])low_l[phase]=ones_l/4095;if(ones_l/4095>high_l[phase])high_l[phase]=ones_l/4095;
   if(ones_r/4095<low_r[phase])low_r[phase]=ones_r/4095;if(ones_r/4095>high_r[phase])high_r[phase]=ones_r/4095;
  end else begin window<=window+1;ones_l<=ones_l+audio_left;ones_r<=ones_r+audio_right;end
  // A new phase starts its windows afresh.
  phase_q<=phase;if(phase!=phase_q)begin window<=0;ones_l<=0;ones_r<=0;end
 end
 reg [1023:0] dspfile;integer noprogram=0,g;
 initial begin
  if(!$value$plusargs("noprogram=%d",noprogram))noprogram=0;
  if(!$value$plusargs("dsp=%s",dspfile))$fatal(1,"missing +dsp");
  $readmemh(dspfile,image);
  // The board writes the DSP program before the machine runs.
  if(noprogram==0)begin
   for(i=0;i<4096;i=i+1)begin @(negedge host_clk);host_address=i[11:0];host_write=1;@(negedge host_clk);host_write=0;repeat(2)@(negedge host_clk);end
   @(negedge host_clk);host_valid=1;repeat(8)@(negedge clk);
  end
  repeat(5)@(negedge clk);reset=0;
  // The feedback registers of the FM chip model start unknown in the
  // simulator and reset does not clear them: the program sets them.
  while(!(marker!=0||cpu_halted||cpu_failed))@(negedge clk);
  if(noprogram!=0)begin
   // No DSP program: the DSP does not answer and the program stops there;
   // the mixer and the FM chip are there.
   repeat(2000)@(negedge clk);
   if(marker!=8'hff||memory.ram['h13002]!=8'h00||memory.ram['h13005]!=8'hee||memory.ram['h13006]!=8'h00||memory.ram['h13007]!=8'hc0)
    $fatal(1,"No program: %h %h %h %h %h",marker,memory.ram['h13002],memory.ram['h13005],memory.ram['h13006],memory.ram['h13007]);
   if(irqs!=0||drq||cycles!=0)$fatal(1,"No program: the card moves");
   $display("PASS MiSTer sound without a DSP program: DSP silent, mixer and FM found");
   $finish;
  end
  repeat(40)@(negedge clk);unknown=0;
  while(!(marker==8'hff||cpu_failed))@(negedge clk);
  repeat(20000)@(negedge clk);
  if(memory.ram['h13002]!=8'haa||memory.ram['h13003]!=8'h03||memory.ram['h13004]!=8'h02)$fatal(1,"DSP: %h %h.%h",memory.ram['h13002],memory.ram['h13003],memory.ram['h13004]);
  if(memory.ram['h13005]!=8'hee||memory.ram['h13006]!=8'h00||memory.ram['h13007]!=8'hc0)$fatal(1,"Mixer and FM: %h %h %h",memory.ram['h13005],memory.ram['h13006],memory.ram['h13007]);
  if(memory.ram['h13008]!=8'h04||memory.ram['h13009]!=8'h05)$fatal(1,"Interrupts counted by the program: %0d %0d",memory.ram['h13008],memory.ram['h13009]);
  // Five blocks of forty: the DSP leaves the mode at the end of the block
  // in which it was told.
  if(irqs!=5||cycles!=200||wrong!=0)$fatal(1,"Card: %0d interrupts, %0d DMA cycles, %0d wrong",irqs,cycles,wrong);
  if(high_runs<irqs-1||low_runs<irqs-1||bytes>irqs*2+2)$fatal(1,"DAC: %0d changes, %0d high, %0d low",bytes,high_runs,low_runs);
  if(drq||irq)$fatal(1,"Card still asks: %b %b",drq,irq);
  // Outputs at volume 1, eight times the card: the voice at full level (E0h
  // and 20h are +-96 of 128) is cut at the ends; with the left level at 0
  // (-46 dB) the left one is near the middle and the right one goes on.
  if(unknown!=0)$fatal(1,"Unknown output levels: %0d",unknown);
  if(low_l[1]>-24000||high_l[1]<24000||low_r[1]>-24000||high_r[1]<24000)$fatal(1,"Outputs playing: %0d..%0d %0d..%0d",low_l[1],high_l[1],low_r[1],high_r[1]);
  if(low_l[2]<-1120||high_l[2]>1120||(low_l[2]>-300&&high_l[2]<300)||low_r[2]>-24000||high_r[2]<24000)$fatal(1,"Outputs with the left level at 0: %0d..%0d %0d..%0d",low_l[2],high_l[2],low_r[2],high_r[2]);
  if(card_seen_next!=0||next_count<1||memory.ram['h1300a]!=8'hf7)$fatal(1,"Channel: %0d %0d %h",card_seen_next,next_count,memory.ram['h1300a]);
  if(memory.ram['h1300b]!=8'ha5)$fatal(1,"FM status at 38Ah: %h",memory.ram['h1300b]);
  // What each card of the menu answers: the whole card, its FM alone at
  // 388h-389h, nothing.
  for(c=0;c<3;c=c+1)begin
   blaster=c==0;fm=c!=2;force pc_valid=1;
   for(p=0;p<65536;p=p+1)begin
    force pc_port=p[15:0];#1;
    want=c==0 ? (p>=16'h220&&p<=16'h226)||(p>=16'h228&&p<=16'h22a)||p==16'h22c||p==16'h22e||(p>=16'h388&&p<=16'h38b) : c==1&&(p==16'h388||p==16'h389);
    if(next_valid!==!want)$fatal(1,"Card %0d port %h: goes on %b",c,p[15:0],next_valid);
   end
   release pc_port;release pc_valid;
  end
  // The Volume of the menu on both sides, with a voice that is not cut: 2, 8
  // and 16 times the card.
  force dut.fm_left=16'sd0;force dut.fm_right=16'sd0;force dut.voice_left=16'sd1000;force dut.voice_right=-16'sd1000;
  for(g=0;g<3;g=g+1)begin
   volume=g[1:0];repeat(40)@(negedge clk);
   if(audio_left!=(g==0?2000:g==1?8000:16000)||audio_right!=(g==0?-2000:g==1?-8000:-16000))$fatal(1,"Volume %0d: %0d %0d",g,audio_left,audio_right);
  end
  $display("PASS MiSTer sound: DSP 3.02, %0d interrupts on IRQ %0d, %0d DMA bytes, outputs %0d..%0d and %0d..%0d, left at level 0 %0d..%0d",
   irqs,IRQ,cycles,low_l[1],high_l[1],low_r[1],high_r[1],low_l[2],high_l[2]);
  $finish;
 end
 initial begin #60000000;$fatal(1,"Watchdog IP %h marker %h irqs %0d cycles %0d bytes %0d: %h %h %h %h %h %h %h %h, drq %b irq %b",cpu_ip,marker,irqs,cycles,bytes,
  memory.ram['h13002],memory.ram['h13003],memory.ram['h13004],memory.ram['h13005],memory.ram['h13006],memory.ram['h13007],memory.ram['h13008],memory.ram['h13009],drq,irq);end
endmodule
