// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The AdLib card of the SiDi build behind the processor: a program finds the
// card by its timer 1, sets a tone and stops. The bench looks at the card's
// registers, its output and the audio pin, and at what goes on to the other
// devices of the external I/O channel.
`timescale 1ns/1ps
module sidi_adlib_tb;
 reg clk=0;always #5 clk=~clk;
 reg reset=1;reg [1:0] divider=0;always @(posedge clk)if(reset)divider<=0;else divider<=divider+1'b1;
 reg [5:0] pit_divider=0;always @(posedge clk)pit_divider<=pit_divider==39?6'd0:pit_divider+1'b1;
 wire cpu_ce=divider==0,service_tick=divider[0],pit_tick=pit_divider==0,rtc_tick=0;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire cpu_halted,cpu_failed;wire [15:0] cpu_ip;
 wire pc_valid,pc_write,pc_word,pc_ready,pc_rsp_valid,pc_rsp_ready;wire [15:0] pc_port,pc_wdata,pc_rdata;wire [1:0] pc_error;
 wire next_valid,next_rsp_ready,audio;
 reg next_rsp_valid=0;reg [15:0] next_port=0;reg speaker=0;
 integer next_count=0,card_seen_next=0;
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high; wire drive_motor,drive_step,io_write_taken;
 pcs286_system #(.MODE(3),.GUEST_SAFE(1),.EXTERNAL_ADLIB_ENABLE(1),.EXTERNAL_ATA_ENABLE(1)) system(.serial_in(5'h1f),.serial_out(),.ram_mib(3'd2),.drq1(1'b0),.dack1_valid(),.dack1_type(),.dack1_wdata(),.dack1_done(1'b0),.dack1_rdata(8'hff),.pc_speaker(),.external_rtc_nmi_mask(1'b0),.external_rtc_calendar_error(1'b0),.cpu_stop_debug(),.bus_debug(),.cpu_debug(),.diagnostic(),.fdc_media_720(1'b0),.fdc_media_present(1'b0),.fdc_media_valid(),.fdc_media_ready(1'b0),.fdc_media_address(),
  .fdc_media_rsp_valid(1'b0),.fdc_media_rsp_ready(),.fdc_media_rdata(8'b0),.fdc_media_error(1'b0),.fdc_media_writable(1'b0),.fdc_media_write(),.fdc_media_wdata(),.clk(clk),.reset(reset),.cpu_ce(cpu_ce),.service_tick(service_tick),.pit_tick(pit_tick),.rtc_tick(rtc_tick),
  .external_irq(16'b0),.external_nmi(1'b0),.vga_io_valid(pc_valid),.vga_io_write(pc_write),.vga_io_word(pc_word),.vga_io_port(pc_port),.vga_io_wdata(pc_wdata),
  .vga_io_ready(pc_ready),.vga_io_rsp_valid(pc_rsp_valid),.vga_io_rsp_ready(pc_rsp_ready),.vga_io_rdata(pc_rdata),.vga_io_error(pc_error),
  .key_valid(1'b0),.key_ready(),.key_data(8'b0),.mouse_event(1'b0),.mouse_buttons(3'b0),.mouse_dx(9'b0),.mouse_dy(9'b0),
  .dev_valid(1'b0),.dev_ready(),.dev_channel(3'b0),.dev_to_memory(1'b0),.dev_wdata(16'b0),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),.a20_enabled(),.nmi_masked(),.rtc_calendar_error(),
  .cpu_reset_count(),.refresh_granted(),.refresh_detect(),.video_awake(),.*);
 // The next device of the channel answers every port with its low byte + 1.
 pcs286_sidi_adlib dut(.clk(clk),.reset(reset),.pit_tick(pit_tick),.io_valid(pc_valid),.io_write(pc_write),.io_port(pc_port),.io_wdata(pc_wdata),
  .io_ready(pc_ready),.io_rsp_valid(pc_rsp_valid),.io_rsp_ready(pc_rsp_ready),.io_rdata(pc_rdata),.io_error(pc_error),
  .next_valid(next_valid),.next_ready(!next_rsp_valid),.next_rsp_valid(next_rsp_valid),.next_rsp_ready(next_rsp_ready),
  .next_rdata({8'h00,next_port[7:0]+8'd1}),.next_error(2'd0),.speaker(speaker),.volume(2'd1),.audio(audio));
 always @(posedge clk)begin
  if(next_valid&&!next_rsp_valid)begin next_rsp_valid<=1;next_port<=pc_port;next_count<=next_count+1;
   if(pc_port[15:1]==15'h01c4)card_seen_next<=card_seen_next+1;end
  else if(next_rsp_valid&&next_rsp_ready)next_rsp_valid<=0;
 end
 reg [7:0] latency=0;reg stalls=0,fail_enable=0;reg [23:0] fail_offset=0;wire [31:0] requests,writes;
 byte_backend #(.RAM_MIB(2)) memory(.*);
 // Audio pin: ones in windows of 4096 clk; output of the card.
 integer ones=0,window=0,low=4096,high=0,pcm_low=0,pcm_high=0,unknown=0;reg measure=0;
 wire signed [15:0] pcm=dut.pcm;
 always @(posedge clk)if(measure)begin
  if(^pcm===1'bx||audio===1'bx)unknown=unknown+1;
  if(pcm<pcm_low)pcm_low=pcm;if(pcm>pcm_high)pcm_high=pcm;
  if(window==4095)begin window<=0;ones<=0;if(ones+audio<low)low=ones+audio;if(ones+audio>high)high=ones+audio;end
  else begin window<=window+1;ones<=ones+audio;end
 end
 initial begin
  repeat(5)@(negedge clk);reset=0;
  while(!(memory.ram['h13000]==8'h11||cpu_halted||cpu_failed))@(negedge clk);
  // The program has set every register of the card to 0. The feedback
  // registers of the chip model start unknown in the simulator and reset
  // does not clear them, so the sum of the pin's modulator starts here.
  dut.mix.sum=0;
  // Silence: the pin is at half its range (card 0, speaker low); the
  // speaker adds 3/16 at this gain.
  measure=1;repeat(20000)@(negedge clk);
  if(unknown!=0||pcm_low!=0||pcm_high!=0||low<2044||high>2052)$fatal(1,"Silence %0d %0d %0d %0d %0d",unknown,pcm_low,pcm_high,low,high);
  speaker=1;low=4096;high=0;window=0;ones=0;repeat(20000)@(negedge clk);
  if(unknown!=0||low<2810||high>2822)$fatal(1,"Speaker level %0d %0d",low,high);
  speaker=0;low=4096;high=0;window=0;ones=0;measure=0;
  memory.ram['h13001]=8'h22;
  while(!(memory.ram['h13000]==8'hcc||cpu_halted||cpu_failed))@(negedge clk);
  measure=1;repeat(400000)@(negedge clk);
  if(cpu_failed||memory.ram['h13000]!=8'hcc)$fatal(1,"Program: marker %h IP %h",memory.ram['h13000],cpu_ip);
  if(dut.card_slot.ym3812.u_base.u_mmr.value_A!=8'h5a)$fatal(1,"Word write to 388h");
  if(^pcm===1'bx||pcm_high<2000||pcm_low>-2000)$fatal(1,"No tone: %0d %0d %b",pcm_low,pcm_high,pcm);
  if(unknown!=0||low>high||high-low<100)$fatal(1,"Audio pin: %0d %0d",low,high);
  if(card_seen_next!=0||next_count<2)$fatal(1,"Channel: %0d %0d",card_seen_next,next_count);
  $display("PASS SiDi AdLib: output %0d..%0d, pin %0d..%0d of 4096, %0d accesses went on",pcm_low,pcm_high,low,high,next_count);
  $finish;
 end
 initial begin #30000000;$fatal(1,"Watchdog IP %h marker %h",cpu_ip,memory.ram['h13000]);end
endmodule
