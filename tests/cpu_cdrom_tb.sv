// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The processor and the board with the fixed disk's channel, the CD-ROM card
// behind it as in the MiSTer body, and the audio sum. The guest is that of
// tools/test_mister_cdrom.py; the disc is a made-up CUE with a data track
// and an audio track, given by a model of hps_io. CARD 0: the build has the
// card and the menu leaves it out. Simulation only.
`timescale 1ns/1ps
module cpu_cdrom_tb;
 parameter integer MODE=0,CARD=1;
 task automatic fail(input string text);begin $display("FAIL %s",text);$fatal(1,"%s",text);end endtask
 reg clk=0;always #5 clk=~clk;reg service=0;initial begin #2;forever #4.3 service=~service;end
 reg reset=1;reg [1:0] divider=0;
 always @(posedge clk)if(reset)divider<=0;else divider<=divider+1'b1;
 wire cpu_ce=divider==0,service_tick=divider[0],pit_tick=0,rtc_tick=0;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high; wire drive_motor,drive_step,io_write_taken;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire io_valid,io_write,io_word,io_ready,io_rsp_valid,io_rsp_ready;wire [15:0] io_port,io_wdata,io_rdata;wire [1:0] io_error;
 wire slot_valid,slot_write,slot_word,slot_ready,slot_rsp_valid,slot_rsp_ready;wire [15:0] slot_port,slot_wdata,slot_rdata;wire [1:0] slot_error;
 wire next_valid,next_write,next_word,next_rsp_ready;wire [15:0] next_port,next_wdata;reg next_rsp_valid=0;
 wire irq14,irq15,cd_valid;wire signed [15:0] cd_left,cd_right,mix_left,mix_right;

 // The fixed disk: every sector is a pattern.
 wire model_40=0,media_present=1,media_writable=1;
 wire block_valid,block_write,block_rsp_ready;wire [31:0] block_lba;
 reg block_ready=0,block_rsp_valid=0,block_error=0,block_load_valid=0;
 reg [7:0] block_read_index=0,block_load_index=0;reg [15:0] block_load_data=0;wire [15:0] block_read_data;
 function automatic [15:0] pattern(input integer i);pattern=16'(i*257)^16'ha65c;endfunction
 integer j;
 initial forever begin
  @(negedge clk);
  if(!reset&&block_valid)begin
   if(block_write)fail("the fixed disk is written");block_ready=1;@(negedge clk);block_ready=0;
   for(j=0;j<256;j=j+1)begin block_load_valid=1;block_load_index=8'(j);block_load_data=pattern(j);@(negedge clk);end
   block_load_valid=0;block_rsp_valid=1;while(!block_rsp_ready)@(negedge clk);@(negedge clk);block_rsp_valid=0;
  end
 end
 pcs286_ata_io #(.GUEST_SAFE(1)) ata(.uio_start(1'b0),.uio_stop(1'b0),.uio_abort(1'b0),.uio_valid(1'b0),.uio_rx(8'b0),.cmos_tx(),.cmos_boot_done(),.cmos_irq8(),.cmos_nmi_mask(),.cmos_calendar_error(),.cmos_save_error(),
  .video_valid(slot_valid),.video_write(slot_write),.video_word(slot_word),.video_port(slot_port),.video_wdata(slot_wdata),
  .video_ready(slot_ready),.video_rsp_valid(slot_rsp_valid),.video_rsp_ready(slot_rsp_ready),.video_rdata(slot_rdata),.video_error(slot_error),.*);

 // The rest of the external channel: nothing of the card's may reach it.
 always @(posedge clk)begin
  next_rsp_valid<=next_valid ? 1'b1:next_rsp_valid&&!next_rsp_ready;
  if(!reset&&next_valid&&(next_port[15:3]==13'h002e||next_port==16'h0376))fail("a port of the card went past it");
  if(!reset&&slot_valid&&(slot_port[15:3]==13'h003e||slot_port==16'h03f6))fail("a port of the fixed disk left its channel");
  if(!reset&&!slot_valid&&io_valid&&io_port[15:3]==13'h003e&&card.command_block)fail("the card answers for the other channel");
 end
 reg [1:0] mounted=0,ack=0;reg [63:0] img_size=0;wire [31:0] lba;wire [5:0] more;wire [1:0] rd;reg [7:0] dout=0;reg wr=0;
 pcs286_mister_cdrom #(.CLOCK_HZ(4000000),.POWER_ON_US(20),.RESET_US(2)) card(.clk(clk),.reset(reset),.present(1'(CARD)),
  .io_valid(slot_valid),.io_write(slot_write),.io_word(slot_word),.io_port(slot_port),.io_wdata(slot_wdata),
  .io_ready(slot_ready),.io_rsp_valid(slot_rsp_valid),.io_rsp_ready(slot_rsp_ready),.io_rdata(slot_rdata),.io_error(slot_error),
  .next_valid(next_valid),.next_write(next_write),.next_word(next_word),.next_port(next_port),.next_wdata(next_wdata),
  .next_ready(1'b1),.next_rsp_valid(next_rsp_valid),.next_rsp_ready(next_rsp_ready),.next_rdata(16'hffff),.next_error(2'd0),
  .irq15(irq15),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),
  .service_clk(service),.img_mounted(mounted),.img_size(img_size),.sd_lba(lba),.sd_blk_cnt(more),.sd_rd(rd),.sd_ack(ack),.sd_buff_dout(dout),.sd_buff_wr(wr));
 localparam signed [15:0] BOARD_LEFT=100,BOARD_RIGHT=-200;
 pcs286_mister_cd_mix mixer(.cd_clk(clk),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),.clk(service),
  .audio_left(BOARD_LEFT),.audio_right(BOARD_RIGHT),.mix_left(mix_left),.mix_right(mix_right));

 wire video_awake;wire mouse_event=1'b0;wire [2:0] mouse_buttons=3'b0;wire [8:0] mouse_dx=9'b0,mouse_dy=9'b0;
 pcs286_system #(.MODE(MODE),.IO_HOLES_FF(1),.GUEST_SAFE(1),.EXTERNAL_ATA_ENABLE(1),.EXTERNAL_CDROM_ENABLE(1)) system(.serial_in(5'h1f),.serial_out(),.ram_mib(3'd2),.drq1(1'b0),.dack1_valid(),.dack1_type(),.dack1_wdata(),.dack1_done(1'b0),.dack1_rdata(8'hff),.pc_speaker(),.external_rtc_nmi_mask(1'b0),.external_rtc_calendar_error(1'b0),
  .diagnostic(),.cpu_stop_debug(),.cpu_debug(),.bus_debug(),.external_irq({irq15,irq14,14'b0}),.external_nmi(1'b0),
  .vga_io_valid(io_valid),.vga_io_write(io_write),.vga_io_word(io_word),.vga_io_port(io_port),.vga_io_wdata(io_wdata),
  .vga_io_ready(io_ready),.vga_io_rsp_valid(io_rsp_valid),.vga_io_rsp_ready(io_rsp_ready),.vga_io_rdata(io_rdata),.vga_io_error(io_error),
  .key_valid(1'b0),.key_ready(),.key_data(8'b0),.dev_valid(1'b0),.dev_ready(),.dev_channel(3'd0),.dev_to_memory(1'b0),.dev_wdata(16'b0),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),.cpu_halted(),.cpu_failed(),.cpu_ip(),
  .a20_enabled(),.nmi_masked(),.rtc_calendar_error(),.cpu_reset_count(),.refresh_granted(),.refresh_detect(),
  .fdc_media_present(1'b0),.fdc_media_720(1'b0),.fdc_media_valid(),.fdc_media_ready(1'b0),.fdc_media_address(),
  .fdc_media_rsp_valid(1'b0),.fdc_media_rsp_ready(),.fdc_media_rdata(8'b0),.fdc_media_error(1'b0),.fdc_media_writable(1'b0),.fdc_media_write(),.fdc_media_wdata(),.*);
 reg [7:0] latency=0;reg stalls=0,fail_enable=0;reg [23:0] fail_offset=0;wire [31:0] requests,writes;byte_backend #(.RAM_MIB(2)) mem(.*);

 // hps_io: slot 0 the sheet, slot 1 the image, 200 sectors. A request is for
 // sd_blk_cnt+1 blocks of 512 bytes.
 string sheet="FILE \"MADE UP.BIN\" BINARY\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00\nTRACK 02 AUDIO\nINDEX 01 00:02:00\n";
 function automatic [7:0] image(input integer n);integer s,b;begin s=n/2352;b=n%2352;image=8'(s*61+(b>>8)*13+b*3+(b>>1));end endfunction
 function automatic signed [15:0] sample(input integer s,input integer f,input integer c);integer n;begin n=s*2352+4*f+2*c;sample={image(n+1),image(n)};end endfunction
 integer k,b,n,unit;
 initial forever begin
  @(posedge service);
  if(rd!=0)begin
   unit=rd[1] ? 1:0;repeat(20)@(posedge service);b=lba;n=512*(more+1);ack[unit]<=1;repeat(6)@(posedge service);
   for(k=0;k<n;k=k+1)begin dout<=unit!=0 ? image(b*512+k):b*512+k<sheet.len() ? sheet[b*512+k]:8'h00;wr<=1;@(posedge service);wr<=0;repeat(3)@(posedge service);end
   repeat(4)@(posedge service);ack<=0;repeat(4)@(posedge service);
  end
 end
 task automatic mount(input integer n,input integer size);begin
  @(posedge service);img_size<=64'(size);@(posedge service);mounted[n]<=1;repeat(20)@(posedge service);mounted<=0;repeat(20)@(posedge service);
 end endtask

 function automatic signed [15:0] limited(input integer v);limited=v>32767 ? 16'sh7fff:v< -32768 ? 16'sh8000:16'(v);endfunction
 // What the sum gives, two clocks after it takes each sample.
 integer heard=0;reg [3:0] taken=0;
 always @(posedge service)begin
  taken<={taken[2:0],mixer.sample_sync[1]!=mixer.sample_seen};
  if(taken[1]&&!reset&&heard<1764&&(heard>0||cd_left!=0||cd_right!=0))begin
   if(mix_left!=limited(BOARD_LEFT+cd_left)||mix_right!=limited(BOARD_RIGHT+cd_right))fail("sum");
   if({cd_left,cd_right}!={sample(155+heard/588,heard%588,0),sample(155+heard/588,heard%588,1)})fail($sformatf("play, frame %0d",heard));
   heard<=heard+1;
  end
 end
 integer io_words=0,cd_words=0,waits=0,irqs=0,i;
 function automatic [7:0] ram(input integer at);ram=mem.ram['h10000+at];endfunction
 always @(posedge clk)if(!reset)begin
  if(io_valid&&io_ready&&io_word&&io_port==16'h01f0)io_words<=io_words+1;
  if(io_valid&&io_ready&&io_word&&io_port==16'h0170)cd_words<=cd_words+1;
  if(system.cpu_failed||system.fault||system.shutdown||system.host_failure||system.overrun)fail($sformatf("processor fault IP%h",system.ip));
  if(ram(16'hf0f)==8'hee)fail($sformatf("guest check IP%h status %h IRQ14 %0d IRQ15 %0d",system.ip,ram(16'hf02),ram(16'hf00),ram(16'hf01)));
 end
 initial begin
  if(!$value$plusargs("waits=%d",waits)||!$value$plusargs("irqs=%d",irqs))fail("missing arguments");
  latency=8'(waits);stalls=waits!=0;
  mount(1,2352*200);mount(0,sheet.len());repeat(4000)@(posedge service);
  @(negedge clk);reset=0;wait(system.halted);repeat(40)@(negedge clk);
  for(i=0;i<256;i=i+1)if({ram(16'h1401+2*i),ram(16'h1400+2*i)}!=pattern(i))fail("fixed disk data");
  if(CARD==0)begin
   if(ram(16'hf0f)!=8'hdd||ram(16'hf00)!=1||ram(16'hf01)!=0||io_words!=256)fail("final state without the card");
   $display("PASS CPU CD-ROM MODE%0d without the card: FFh at its ports, the fixed disk reads",MODE);$finish;
  end
  if(ram(16'hf0f)!=8'hcc||ram(16'hf00)!=2||ram(16'hf01)!=8'(irqs)||io_words!=512)
   fail($sformatf("final state %h IRQ14 %0d IRQ15 %0d words %0d",ram(16'hf0f),ram(16'hf00),ram(16'hf01),io_words));
  for(i=0;i<256;i=i+1)if({ram(16'h1601+2*i),ram(16'h1600+2*i)}!=pattern(i))fail("fixed disk data while the disc plays");
  if(ram(16'h1001)!=8'h85)fail("IDENTIFY PACKET DEVICE word 0");
  if((ram(16'h1202)&8'h0f)!=6||ram(16'h120c)!=8'h29)fail("sense data after power-on");
  if({ram(16'h1220),ram(16'h1221),ram(16'h1222),ram(16'h1223),ram(16'h1224),ram(16'h1225),ram(16'h1226),ram(16'h1227)}!={32'd199,32'd2048})fail("capacity");
  for(i=0;i<4096;i=i+1)if(ram(16'h2000+i)!=image((20+i/2048)*2352+16+i%2048))fail($sformatf("READ(10) byte %0d",i));
  while(heard<1764)@(posedge service);
  $display("PASS CPU CD-ROM MODE%0d waits%0d: signature, %0d IRQ15, 2 IRQ14, %0d words at 170h and 512 at 1F0h, %0d audio frames at the sum",MODE,waits,irqs,cd_words,heard);$finish;
 end
 initial begin #10000000;fail($sformatf("watchdog IP%h status %h IRQ14 %0d IRQ15 %0d",system.ip,ram(16'hf02),ram(16'hf00),ram(16'hf01)));end
endmodule
