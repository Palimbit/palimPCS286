// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The CD-ROM card (pcs286_mister_cdrom) with its drive, the disc from two
// image slots and the audio sum, between a host that runs ATAPI commands and
// a model of hps_io (WIDE=0, 512-byte blocks). The images are made up here.
// The drive's audio clock is sped up (CLOCK_HZ); simulation only.
`timescale 1ns/1ps
module mister_cd_image_tb;
 reg clk=0,service=0;always #10.417 clk=!clk;initial begin #3;forever #8.889 service=!service;end
 reg reset=1,present=0;
 reg io_valid=0,io_write=0,io_word=0;reg [15:0] io_port=0,io_wdata=0;
 wire io_ready,io_rsp_valid;wire [15:0] io_rdata;wire [1:0] io_error;
 wire next_valid,next_write,next_word,next_rsp_ready;wire [15:0] next_port,next_wdata;reg next_rsp_valid=0;
 always @(posedge clk)next_rsp_valid<=next_valid?1'b1:next_rsp_valid&&!next_rsp_ready;
 wire irq15,cd_valid;wire signed [15:0] cd_left,cd_right,mix_left,mix_right;
 reg [1:0] mounted=0,ack=0;reg [63:0] img_size=0;wire [31:0] lba;wire [5:0] more;wire [1:0] rd;reg [7:0] dout=0;reg wr=0;
 pcs286_mister_cdrom #(.CLOCK_HZ(4000000),.POWER_ON_US(20),.RESET_US(2),.HOST_TIMEOUT(300000)) card(.clk(clk),.reset(reset),.present(present),
  .io_valid(io_valid),.io_write(io_write),.io_word(io_word),.io_port(io_port),.io_wdata(io_wdata),
  .io_ready(io_ready),.io_rsp_valid(io_rsp_valid),.io_rsp_ready(1'b1),.io_rdata(io_rdata),.io_error(io_error),
  .next_valid(next_valid),.next_write(next_write),.next_word(next_word),.next_port(next_port),.next_wdata(next_wdata),
  .next_ready(1'b1),.next_rsp_valid(next_rsp_valid),.next_rsp_ready(next_rsp_ready),.next_rdata(16'h5ac3),.next_error(2'd0),
  .irq15(irq15),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),
  .service_clk(service),.img_mounted(mounted),.img_size(img_size),.sd_lba(lba),.sd_blk_cnt(more),.sd_rd(rd),.sd_ack(ack),.sd_buff_dout(dout),.sd_buff_wr(wr));
 reg signed [15:0] base_left=0,base_right=0;
 pcs286_mister_cd_mix mixer(.cd_clk(clk),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),.clk(service),
  .audio_left(base_left),.audio_right(base_right),.mix_left(mix_left),.mix_right(mix_right));
 task automatic fail(input string text);begin $display("FAIL %s",text);$fatal(1,"%s",text);end endtask

 // ------------------------------------------------------------ hps_io
 string sheet="";reg slot_a_sheet=0;integer gap=4,blocks=0,requests=0,latency=0,stall=-1,fault=0,last_block=0;
 function automatic [7:0] iso_byte(input integer n);iso_byte=8'((n>>11)*37+(n>>8)*5+n);endfunction
 function automatic [7:0] bin_byte(input integer n);integer s,b;begin s=n/2352;b=n%2352;bin_byte=8'(s*61+(b>>8)*13+b*3+(b>>1));end endfunction
 initial begin:hps
  integer b,k,n,unit;
  forever begin
   @(posedge service);
   if(rd!=0&&fault!=2)begin
    unit=rd[1]?1:0;repeat(5+$urandom_range(40)+(requests==stall?112500:latency))@(posedge service);
    b=lba;last_block=b;ack[unit]<=1;blocks=blocks+more+1;requests=requests+1;n=fault==1 ? 300:512*(more+1);
    repeat(6)@(posedge service);
    for(k=0;k<n;k=k+1)begin
     dout<=unit?bin_byte(b*512+k):!slot_a_sheet?iso_byte(b*512+k):b*512+k<sheet.len()?sheet[b*512+k]:8'h41;
     wr<=1;@(posedge service);wr<=0;repeat(gap-1)@(posedge service);
    end
    repeat(4)@(posedge service);ack<=0;fault=fault==1 ? 0:fault;repeat(4)@(posedge service);
   end
  end
 end
 task automatic mount(input integer unit,input integer size);begin
  @(posedge service);img_size<=64'(size);@(posedge service);mounted[unit]<=1;repeat(20)@(posedge service);mounted<=0;
  repeat(20)@(posedge service);
 end endtask
 task automatic settle;begin
  repeat(50)@(posedge service);while(card.disc.host!=0||card.disc.mounted_event!=0)@(posedge service);repeat(20)@(posedge clk);
 end endtask
 task automatic mount_iso(input integer size);begin slot_a_sheet=0;mount(0,size);settle();end endtask
 task automatic mount_sheet(input string text);begin sheet=text;slot_a_sheet=1;mount(0,text.len());settle();end endtask

 // -------------------------------------------------------------- host
 reg [15:0] q;
 // With the drives in use one word at most waits in the queue.
 wire [4:0] waiting=card.disc.queue_in-card.disc.queue_out;
 always @(negedge clk)if(waiting>1)begin $display("FAIL %0d words wait in the queue",waiting);$fatal(1,"queue");end
 task automatic access(input w,input word,input [15:0] port,input [15:0] data);begin
  @(negedge clk);io_valid=1;io_write=w;io_word=word;io_port=port;io_wdata=data;
  while(!io_ready)@(negedge clk);@(negedge clk);io_valid=0;while(!io_rsp_valid)@(negedge clk);q=io_rdata;@(negedge clk);
 end endtask
 task automatic out(input [15:0] port,input [7:0] v);access(1,0,port,{8'd0,v});endtask
 task automatic in(input [15:0] port);access(0,0,port,0);endtask
 task automatic wait_irq(input string what);integer n;begin n=0;
  // The host reads the alternate status all the time: the small drive leaves
  // sec_rd_ready low in the clock of each access.
  while(!irq15)begin in(16'h376);n=n+1;if(n>400000)fail({"no IRQ15: ",what});end end endtask
 reg [7:0] data[0:65535];integer count;reg [7:0] status,error;reg [95:0] pk;integer stop_after=0;
 // pk is the packet, its byte 0 in bits 95-88.
 task automatic packet(input string what);integer i,n;begin
  count=0;do in(16'h376);while(q[7]);
  out(16'h176,8'ha0);out(16'h171,0);out(16'h174,8'h00);out(16'h175,8'h08);out(16'h177,8'ha0);
  do in(16'h376);while(q[7]);if(!q[3])fail({what,": no packet DRQ"});
  for(i=0;i<6;i=i+1)access(1,1,16'h170,{pk[95-16*i-8 -:8],pk[95-16*i -:8]});
  if(stop_after==0)begin
   status=8;
   while(status[3])begin
    wait_irq(what);in(16'h177);status=q[7:0];
    if(status[3])begin
     in(16'h174);n=q[7:0];in(16'h175);n=n+256*q[7:0];
     for(i=0;i<n;i=i+2)begin access(0,1,16'h170,0);data[count]=q[7:0];data[count+1]=q[15:8];count=count+2;end
    end
   end
   in(16'h171);error=q[7:0];
  end
 end endtask
 task automatic good(input string what);if(status[0])fail($sformatf("%s: error %02h",what,error));endtask
 task automatic sense(input [7:0] key,input [7:0] asc,input string what);begin
  if(!status[0])fail({what,": no error"});
  pk={8'h03,24'd0,8'd18,56'd0};packet("sense");if(data[2][3:0]!=key[3:0]||data[12]!=asc)fail($sformatf("%s: sense %h/%h",what,data[2],data[12]));
 end endtask
 task automatic ready(input string what);begin // the unit attention of a changed disc, then no error
  pk=96'd0;packet(what);if(error[7:4]!=6)fail({what,": no unit attention"});
  pk={8'h03,24'd0,8'd18,56'd0};packet("sense");pk=96'd0;packet(what);good(what);
 end endtask
 task automatic no_disc(input string what);begin
  pk=96'd0;packet(what);if(error[7:4]==6)begin pk={8'h03,24'd0,8'd18,56'd0};packet("sense");pk=96'd0;packet(what);end
  sense(2,8'h3a,what);
 end endtask
 task automatic read(input [31:0] at,input [15:0] n,input string what);begin pk={8'h28,8'd0,at,8'd0,n,24'd0};packet(what);end endtask
 task automatic same_iso(input integer at,input integer n,input string what);integer i;begin
  read(at,16'(n),what);good(what);if(count!=n*2048)fail({what,": length"});
  for(i=0;i<count;i=i+1)if(data[i]!==iso_byte(at*2048+i))fail($sformatf("%s: byte %0d is %h",what,i,data[i]));
 end endtask
 function automatic integer be(input integer i);be={data[i],data[i+1],data[i+2],data[i+3]};endfunction
 // READ TOC, format 0: the control and address of every track and the lead-out.
 task automatic toc(input integer n,input integer a0,a1,a2,a3,input [3:0] audio);integer i,e;begin
  pk={8'h43,48'd0,16'd100,24'd0};packet("TOC");good("TOC");
  if(count!=4+8*(n+1)||data[3]!=n)fail($sformatf("TOC of %0d tracks: %0d bytes, last %0d",n,count,data[3]));
  for(i=0;i<=n;i=i+1)begin
   e=i==0 ? a0:i==1 ? a1:i==2 ? a2:a3;
   if(be(8+8*i)!=e||(i<n&&data[5+8*i]!=(audio[i]?8'h10:8'h14)))fail($sformatf("TOC entry %0d: %0d %h",i,be(8+8*i),data[5+8*i]));
  end
 end endtask
 task automatic rejected(input string text,input string what);begin mount_sheet(text);no_disc({"rejected sheet, ",what});end endtask

 // The samples that reach the sum, at each change of the drive's output.
 reg recording=0;integer samples=0;reg [31:0] heard[0:8191];reg toggle_q=0;
 always @(posedge service)begin
  toggle_q<=mixer.sample_seen;
  if(recording&&toggle_q!=mixer.sample_seen&&samples<8192)begin heard[samples]<=0;samples<=samples+1;end
 end
 // One clock after the sum has taken them.
 reg [2:0] late=0;always @(posedge service)begin late<={late[1:0],recording&&toggle_q!=mixer.sample_seen};if(late[2]&&samples>0)heard[samples-1]<={mix_left,mix_right};end

 function automatic signed [15:0] sample(input integer lba_image,input integer frame,input integer channel);
  integer n;begin n=lba_image*2352+4*frame+2*channel;sample={bin_byte(n+1),bin_byte(n)};end endfunction
 function automatic signed [15:0] limited(input integer v);limited=v>32767 ? 16'sh7fff:v< -32768 ? 16'sh8000:16'(v);endfunction
 integer i,k,start,seen;string body;
 // +resets: a READ of two blocks cut at every phase, in clocks from the packet,
 // by SRST (+kind=0), DEVICE RESET (1) or the bus reset (2); then IDENTIFY
 // PACKET DEVICE and a READ of other blocks must be right.
 integer phase,first=0,last=26000,step=101,kind=0,phases=0;reg cut;reg [15:0] identity[0:255];reg [31:0] other;
 task automatic identify(input check);integer n;begin
  out(16'h176,8'ha0);out(16'h177,8'ha1);n=0;do begin in(16'h376);n=n+1;end while((q[7]||!q[3])&&n<400000);
  if(n>=400000)fail($sformatf("IDENTIFY after a reset at %0d: status %h",phase,q));
  for(n=0;n<256;n=n+1)begin access(0,1,16'h170,0);if(!check)identity[n]=q;else if(q!==identity[n])fail($sformatf("IDENTIFY after a reset at %0d: word %0d is %h",phase,n,q));end
  in(16'h177);
 end endtask
 // Where the phases fell: before the data of block 0, in block n, after it, and
 // after the whole command.
 integer where[0:4],place;
 task automatic resets;integer n;begin
  for(n=0;n<5;n=n+1)where[n]=0;
  void'($value$plusargs("first=%d",first));void'($value$plusargs("last=%d",last));void'($value$plusargs("step=%d",step));void'($value$plusargs("kind=%d",kind));void'($value$plusargs("latency=%d",latency));
  present=1;reset=1;repeat(5)@(posedge clk);reset=0;mount_iso(40*2048);ready("ISO");phase=-1;identify(0);
  for(phase=first;phase<=last;phase=phase+step)begin
   phases=phases+1;stop_after=1;pk={8'h28,8'd0,32'd9,8'd0,16'd2,24'd0};packet("cut");stop_after=0;cut=0;place=0;
   fork
    begin repeat(phase)@(negedge clk);cut=1;end
    // The program goes on with the READ until the reset.
    while(!cut)begin
     in(16'h376);
     if(!cut&&q[3]&&!q[7])begin in(16'h177);if(place<4)place=place+1;for(n=0;n<1024&&!cut;n=n+1)access(0,1,16'h170,0);if(!cut)place=place+1;end
    end
   join
   where[place]=where[place]+1;
   if(kind==0)begin out(16'h376,4);out(16'h376,0);end else if(kind==1)out(16'h177,8'h08);
   else begin reset=1;repeat(5)@(negedge clk);reset=0;end
   n=0;do begin in(16'h376);n=n+1;end while(q[7]&&n<400000);if(n>=400000)fail($sformatf("BSY after a reset at %0d",phase));
   if(kind==2)ready("after the bus reset");
   identify(1);other=20+phases%15;same_iso(other,1,$sformatf("READ after a reset at %0d",phase));
   if(last_block!=other*4+3&&last_block!=other*4)fail($sformatf("the host served block %0d after a reset at %0d",last_block,phase));
  end
  if($test$plusargs("whole")!=0&&place!=4)fail("the last phase falls before the end of the command");
  $display("PASS mister CD resets: kind %0d, host latency %0d: %0d phases, %0d to %0d clocks after the packet; %0d before the data, %0d in block 0, %0d between, %0d in block 1, %0d after",kind,latency,phases,first,last,where[0],where[1],where[2],where[3],where[4]);$finish;
 end endtask
 initial begin
  repeat(20)@(posedge clk);reset=0;
  if($test$plusargs("resets")!=0)resets();
  // The slot without the card.
  mount(1,0);in(16'h177);if(q!=16'hffff||irq15)fail("ports without the card");
  out(16'h177,8'ha1);access(0,1,16'h170,0);if(q!=16'hffff)fail("data port without the card");
  reset=1;present=1;repeat(5)@(posedge clk);reset=0;
  // Ports: the others pass, the card's do not.
  in(16'h178);if(q!=16'h5ac3)fail("178h");in(16'h377);if(q!=16'h5ac3)fail("377h");in(16'h1f7);if(q!=16'h5ac3)fail("1F7h");
  do in(16'h376);while(q[7]);
  in(16'h174);if(q[7:0]!=8'h14)fail("signature");in(16'h175);if(q[7:0]!=8'heb)fail("signature");
  out(16'h176,8'hb0);in(16'h177);if(q[7:0]!=0)fail("Device 1 answers");out(16'h176,8'ha0);
  no_disc("power on");
  $display("PASS CARD ports, absent card, signature, no Device 1");

  mount_iso(40*2048);ready("ISO");
  pk={8'h25,88'd0};packet("capacity");good("capacity");if(be(0)!=39||be(4)!=2048)fail("ISO capacity");
  blocks=0;requests=0;same_iso(17,2,"ISO read");if(blocks!=8||requests!=2)fail("ISO blocks");
  gap=9;same_iso(39,1,"ISO last block");gap=4;
  read(39,2,"range");sense(5,8'h21,"range");
  toc(1,0,40,0,0,0);
  // A block that is short, and one that never comes.
  fault=1;read(3,1,"short block");sense(3,8'h11,"short block");same_iso(3,1,"after the short block");
  fault=2;read(4,1,"no answer");sense(3,8'h11,"no answer");fault=0;same_iso(4,1,"after no answer");
  // SRST and the bus reset in the middle of a sector.
  for(i=0;i<2;i=i+1)begin
   stop_after=1;pk={8'h28,8'd0,32'd9,8'd0,16'd1,24'd0};packet("cut");stop_after=0;
   while(card.disc.left>700||card.disc.core!=1)@(negedge clk);
   if(i==0)begin out(16'h376,4);out(16'h376,0);end
   else begin reset=1;repeat(5)@(negedge clk);reset=0;end
   if(i==1)ready("after the bus reset");same_iso(10+i,1,"read after a reset in a read");
  end
  // An image in slot B is not part of an ISO disc.
  mount(1,2352*300);settle();pk=96'd0;packet("slot B");good("slot B changed the ISO disc");
  same_iso(12,1,"ISO after slot B");
  mount_iso(20*2048);pk=0;packet("swap");sense(6,8'h28,"swap");same_iso(19,1,"second ISO");
  mount_iso(40*2048+512);no_disc("ISO of a wrong size");
  mount_iso(0);no_disc("empty slot");
  $display("PASS ISO reads, errors, resets in a read, swap, wrong sizes");

  // Data track, audio with its pre-gap in the image, audio with a PREGAP.
  body={"REM made up\015\nTITLE \"index 01 PREGAP\"\015\nfile \"a disc.bin\" BINARY\015\n  TRACK 01 MODE1/2352\015\n    INDEX 01 00:00:00\015\n",
   "  TRACK 02 AUDIO\015\n    INDEX 00 00:01:25\015\n    INDEX 01 00:02:00\015\n  TRACK 03 audio\015\n    PREGAP 00:00:10\015\n    INDEX 01 00:03:05\015\n    INDEX 02 00:03:20"};
  mount(1,0);settle();mount_sheet(body);no_disc("sheet without its image");
  mount(1,2352*300);settle();ready("CUE");
  toc(3,0,150,240,310,4'b0110);
  read(33,2,"CUE data");good("CUE data");
  for(i=0;i<4096;i=i+1)if(data[i]!==bin_byte((33+i/2048)*2352+16+i%2048))fail($sformatf("CUE data byte %0d",i));
  read(150,1,"audio block");sense(5,8'h64,"audio block");
  // Track 2 from its pre-gap in the image; then the silence before track 3
  // and the 10 sectors that separate the disc from the image.
  for(k=0;k<3;k=k+1)begin
   start=k==0 ? 101:k==1 ? 238:241;
   base_left=k==1 ? 16'sd1000:k==2 ? 16'sd30000:16'sd0;base_right=k==1 ? -16'sd77:k==2 ? -16'sd30000:16'sd0;
   samples=0;pk={8'h45,8'd0,32'(start),8'd0,16'd3,24'd0};packet("play");good("play");recording=1;
   while(samples<1900)@(posedge service);recording=0;repeat(10)@(posedge service);
   // The first frame heard, then every one after it without a gap.
   seen=0;while(seen<1900&&heard[seen]=={base_left,base_right})seen=seen+1;
   if(k==1&&(seen<1176||seen>1260))fail($sformatf("silence before track 3: %0d frames",seen));
   if(k!=1&&seen>200)fail("nothing heard");
   for(i=0;i<(k==1 ? 588:1700);i=i+1)
    if(heard[seen+i]!={limited(base_left+sample((k==0 ? 101:k==1 ? 230:231)+i/588,i%588,0)),limited(base_right+sample((k==0 ? 101:k==1 ? 230:231)+i/588,i%588,1))})
     fail($sformatf("play %0d frame %0d is %h",k,i,heard[seen+i]));
  end
  // A slow host: 0.6 ms for each request, 7 ms of music at this audio clock,
  // and once 2 ms, 24 ms of music.
  base_left=0;base_right=0;latency=33700;requests=0;stall=8;samples=0;
  pk={8'h45,8'd0,32'd241,8'd0,16'd12,24'd0};packet("slow play");good("slow play");recording=1;
  while(samples<7300)@(posedge service);recording=0;latency=0;stall=-1;repeat(10)@(posedge service);
  seen=0;while(seen<1200&&heard[seen]==0)seen=seen+1;
  for(i=0;i<12*588&&seen+i<7300;i=i+1)
   if(heard[seen+i]!={sample(231+i/588,i%588,0),sample(231+i/588,i%588,1)})fail($sformatf("slow play frame %0d is %h",i,heard[seen+i]));
  if(requests!=12)fail($sformatf("%0d requests for 12 sectors",requests));
  $display("PASS CUE audio without gaps from a slow host");
  pk={8'h4e,88'd0};packet("stop");good("stop");base_left=5;base_right=-6;repeat(200)@(posedge clk);
  if(mix_left!=5||mix_right!=-6)fail("sum after a stop");
  $display("PASS CUE table of contents, data track, audio at the sum");

  // The same disc from a sheet of more than one block, with the old line ends.
  body={"REM ",{40{"0123456789abcdef"}},"\nFILE X BINARY\nTRACK 1 MODE1/2352\nINDEX 1 00:00:00\nTRACK 2 AUDIO\nINDEX 1 00:02:00\n"};
  blocks=0;mount_sheet(body);if(blocks!=2)fail("sheet blocks");ready("long sheet");toc(2,0,150,300,0,4'b0010);
  rejected("FILE A BINARY\nTRACK 01 MODE2/2352\nINDEX 01 00:00:00\n","mode");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nFILE B BINARY\nTRACK 02 AUDIO\nINDEX 01 00:00:00\n","two files");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nPOSTGAP 00:02:00\n","POSTGAP");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 00 00:00:00\nTRACK 02 AUDIO\nINDEX 01 00:01:00\n","no INDEX 01");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00:00\nTRACK 02 AUDIO","last track without INDEX 01");
  rejected("FILE A BINARY\nTRACK 02 AUDIO\nINDEX 01 00:00:00\n","order");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:00\n","time");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01\n","no time");
  rejected("FILE A BINARY\nTRACK 01 AUDIO\nINDEX 01 00:04:00\n","past the image");
  rejected("REM nothing","no track");
  mount_sheet("TRACK 01 AUDIO\nINDEX 01 00:00:00\n");ready("smallest sheet");toc(1,0,300,0,0,4'b0001);
  mount(1,2352*300+16);settle();no_disc("image of a wrong size");
  mount(1,2352*77);settle();ready("smaller image");toc(1,0,77,0,0,4'b0001);
  // Back to an ISO disc.
  mount_iso(16*2048);ready("ISO again");same_iso(15,1,"ISO again");
  $display("PASS CUE sheets rejected, long sheet, image changes");
  $display("PASS mister CD image");$finish;
 end
 initial begin #80000000;if($test$plusargs("resets")!=0)#1200000000;fail("watchdog");end
endmodule
