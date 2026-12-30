// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_sidi_storage and pcs286_sidi_ata_rtc with a model of the board's
// microcontroller (a BIOS file in frames of 4096 bytes, sector polls, sector transfers, insertions, resets):
// the battery file is loaded before the machine runs, the guest's index is
// kept, a change is saved after the quiet time and only then, the menu text
// is read whole between sector transfers, a file
// inserted later is not written before it is loaded, and drive A and the
// disk keep their sectors with saves in between. Keys and mouse packets the
// keyboard does not take for a long time never hold the port: sectors still
// arrive, and what is delivered later is whole frames in order. At the end,
// BIOS files with more than the 65,536 words: the next 4,096 bytes are the
// sound card's DSP program, whole or not, and nothing more is taken.
// CDROM=1: the storage module with the disc's menu entry. What the
// microcontroller sends for an image in slot 3 and for a disc image (index 3,
// then the commands of an image in slot 1) leaves the three drives alone.
// A fixed disk image put in, changed or taken out resets the machine once, with
// the guest idle, reading or writing: the battery bytes and the floppy stay,
// and nothing meant for the old image reaches the new one. No other image does.
module sidi_storage_tb #(parameter CDROM=0,CUTS=40);
 // Reset rises after time 0: with no edge, Verilator leaves the registers
 // of an asynchronous reset as they started.
 reg clk=0;always #10 clk=!clk;reg reset=0;initial #1 reset=1;
 reg sck=1,mosi=0,sd_n=1,so_n=1,su_n=1;wire miso;
 wire run,failed;reg fv=0,fw=0;reg [20:0] fa=0;reg [7:0] fd=0;wire fr,frv,fe;wire [7:0] frd;
 wire bv,br,bw,blv,brv,brr,be;wire [31:0] bl;wire [7:0] bri,bli;wire [15:0] brd,bld;
 wire ca,cs,cw,cy,cc;wire [7:0] cd,cq;wire [5:0] ci;wire dp,d40,dw,fp;
 wire kv;reg kr=0,taking=1;wire [7:0] kd;wire [2:0] mk;reg [9:0] sent[0:1023],got_in[0:1023];integer sn=0,gn=0,frames=0,m;reg [2:0] flen[0:255];
 always @(posedge clk)begin kr<=taking&&$urandom%3!=0;if(kv&&kr)begin got_in[gn]<={mk[1:0],kd};gn<=gn+1;end end
 reg [5:0] div=0;reg [10:0] tick_div=0;always @(posedge clk)tick_div<=tick_div==1464?0:tick_div+1;wire tick=tick_div==0;
 // The BIOS as the memory takes it, not always at once.
 wire lv;reg lr=0;wire [15:0] lw,ld;integer words=0;always @(posedge clk)begin lr<=$urandom%4!=0;
  if(lv&&lr)begin if(lw!==words[15:0]||ld!=={rom(2*words+1),rom(2*words)})begin $display("FAIL BIOS word %0d: %h %h",words,lw,ld);$fatal(1);end words<=words+1;end end
 function [7:0] rom(input integer n);rom=8'(n*13+n/256*7+n/4096);endfunction
 // The DSP program as its memory takes it.
 wire sw,sv;wire [11:0] sa;wire [7:0] sq;integer sbytes=0,sbad=0;
 always @(posedge clk)if(sw)begin sbytes<=sbytes+1;if(sa!==sbytes[11:0]||sq!==rom(131072+sbytes))sbad<=sbad+1;end
 // The menu picture as its memory takes it.
 wire [2:0] ram;wire [1:0] vol,sc;wire so,si,cf,cs16;
 wire ow,menu;wire [10:0] oa;wire [7:0] od;reg [7:0] picture[0:2047];integer ons=0;always @(posedge clk)if(ow)begin picture[oa]<=od;ons<=ons+1;end
 pcs286_sidi_storage #(.SLOW_ENGINE(2),.CDROM(CDROM)) storage(.clk(clk),.reset(reset),.slow_tick(tick&&run),.sck(sck),.mosi(mosi),.ss_data_n(sd_n),.ss_osd_n(so_n),.ss_user_n(su_n),.miso(miso),
  .run(run),.ram_mib(ram),.volume(vol),.speaker_on(so),.sound_card(sc),.sound_irq7(si),.cd_fitted(cf),.cpu_fast(cs16),.flush(),.failed(failed),.load_valid(lv),.load_ready(lr),.load_word(lw),.load_data(ld),
  .sound_write(sw),.sound_address(sa),.sound_data(sq),.sound_valid(sv),
  .osd_write(ow),.osd_address(oa),.osd_data(od),.osd_enabled(menu),.key_valid(kv),.key_ready(kr),.key_data(kd),.mouse_event(),.mouse_buttons(mk),.mouse_dx(),.mouse_dy(),
  .floppy_present(fp),.floppy_720(),.floppy_writable(),.floppy_valid(fv),.floppy_write(fw),.floppy_ready(fr),.floppy_address(fa),.floppy_wdata(fd),
  .floppy_rsp_valid(frv),.floppy_rsp_ready(1'b1),.floppy_rdata(frd),.floppy_error(fe),
  .disk_present(dp),.disk_40(d40),.disk_writable(dw),.block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),.block_read_index(bri),.block_read_data(brd),
  .block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),.block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be),
  .battery_active(ca),.battery_address(cs),.battery_write(cw),.battery_data(cd),.battery_busy(cy),.battery_changed(cc),.battery_index(ci),.battery_q(cq),
  .cd_hold(1'b0),.cd_valid(),.cd_sof(),.cd_data(),.cd_clock(),.cd_reset(),.cd_enable(),.cd_first(),.cd_byte(),.cd_command(),.cd_count(),.cd_reply(8'd0));
 reg iv=0,iw=0,ww=0;reg [15:0] ip=0,id=0;wire ir,irv;wire [15:0] iq;wire [1:0] ie;
 pcs286_sidi_ata_rtc devices(.clk(clk),.reset(reset),.board_reset(!run),.rtc_tick(tick),.io_valid(iv),.io_write(iw),.io_word(ww),.io_port(ip),.io_wdata(id),
  .io_ready(ir),.io_rsp_valid(irv),.io_rsp_ready(1'b1),.io_rdata(iq),.io_error(ie),
  .video_valid(),.video_write(),.video_word(),.video_port(),.video_wdata(),.video_ready(1'b1),.video_rsp_valid(1'b1),.video_rsp_ready(),.video_rdata(16'h1234),.video_error(2'd0),
  .battery_active(ca),.battery_address(cs),.battery_write(cw),.battery_data(cd),.battery_busy(cy),.battery_changed(cc),.battery_index(ci),.battery_q(cq),
  .irq8(),.nmi_mask(),.irq14(),.media_present(dp),.model_40(d40),.media_writable(1'b1),
  .block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),.block_read_index(bri),.block_read_data(brd),
  .block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),.block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be));
 // Resets of the machine.
 reg was=0;integer falls=0;always @(posedge clk)begin was<=run;if(was&&!run)falls<=falls+1;end
 // ---- Microcontroller: three images, 512 bytes a sector.
 reg [7:0] nvr[0:511],a[0:1023],c[0:1023];integer i,j,k,saves=0,loads=0,swaps=0;reg [7:0] in;reg stop=0;
 task byte_(input [7:0] o);begin for(k=7;k>=0;k=k-1)begin sck=0;mosi=o[k];#60;in[k]=miso;sck=1;#60;end end endtask
 task open(input user);begin #100;if(user)su_n=0;else sd_n=0;#100;end endtask
 task close;begin #100;su_n=1;sd_n=1;#600;end endtask
 task menu_frame(input [7:0] first,input integer n,input [7:0] seed);begin #100;so_n=0;#100;byte_(first);for(j=0;j<n;j=j+1)byte_(seed==0?8'h00:8'(seed+j*3+j/256));#100;so_n=1;#600;end endtask
 task button(input [7:0] v);begin open(1);byte_(8'h01);byte_(v);close;end endtask
 task mount(input [7:0] unit,input [31:0] size);begin
  open(1);byte_(8'h1d);for(j=0;j<8;j=j+1)byte_(j<4?size[8*j+:8]:8'h00);close;open(1);byte_(8'h1c);byte_(unit);close;end endtask
 // Command 1Eh: the 32 bits of the options.
 task all_options(input [31:0] v);begin open(1);byte_(8'h1e);byte_(v[7:0]);byte_(v[15:8]);byte_(v[23:16]);byte_(v[31:24]);close;end endtask
 task status(input [7:0] v);begin open(1);byte_(8'h15);byte_(v);close;end endtask
 task bios;begin open(0);byte_(8'h55);byte_(8'h00);close;open(0);byte_(8'h53);byte_(8'hff);close;
  // Frames of 4096 bytes, the last one shorter.
  for(i=0;i<9000;i=i+4096)begin open(0);byte_(8'h54);for(j=i;j<i+4096&&j<9000;j=j+1)byte_(rom(j));close;end
  open(0);byte_(8'h53);byte_(8'h00);close;end endtask
 task file(input integer n);begin words=0;sbytes=0;open(0);byte_(8'h55);byte_(8'h00);close;open(0);byte_(8'h53);byte_(8'hff);close;
  for(i=0;i<n;i=i+4096)begin open(0);byte_(8'h54);for(j=i;j<i+4096&&j<n;j=j+1)byte_(rom(j));close;end
  open(0);byte_(8'h53);byte_(8'h00);close;repeat(20)@(negedge clk);end endtask
 // Command 1Eh, eight bytes with the low one first: each option of the menu.
 task options(input [63:0] v,input [2:0] m,input [1:0] g,c,input s,q,d,w,x);begin
  open(1);byte_(8'h1e);for(j=0;j<8;j=j+1)byte_(v[8*j+:8]);close;#200;
  check(ram==m&&vol==g&&sc==c&&so==s&&si==q&&cf==d&&cs16==v[3]&&storage.floppy_writable==w&&storage.disk_writable==x&&run==!v[0],"menu options");end endtask
 reg rd,wr;reg [1:0] unit;reg [31:0] lba;integer menus=0;
 // The menu text, command 14h: every character, then zeros.
 task menu_text;begin
  open(1);byte_(8'h14);
  for(j=0;j<storage.CONF_LEN+3;j=j+1)begin
   byte_(0);
   if(in!==(j>=storage.CONF_LEN?8'h00:CDROM!=0?8'(storage.CONF_CD>>((storage.CONF_LEN-1-j)*8)):8'(storage.CONF>>((storage.CONF_LEN-1-j)*8))))begin $display("FAIL menu text, character %0d: %h",j,in);$fatal(1);end
  end
  close;menus=menus+1;
 end endtask
 task poll;begin
  if(saves%2==1||loads%3==2)menu_text;
  open(1);byte_(8'h16);byte_(0);{wr,rd}=in[1:0];if(in[7:2]!=6'b011001)begin $display("FAIL status %h",in);$fatal(1);end
  byte_(0);unit=in[1:0];for(j=3;j>=0;j=j-1)begin byte_(0);lba[8*j+:8]=in;end close;
  if(rd||wr)begin
   if(unit==3||unit==2&&lba!=0||unit<2&&lba>1)begin $display("FAIL sector %0d of %0d",lba,unit);$fatal(1);end
   open(1);byte_(rd?8'h17:8'h18);
   for(j=0;j<512;j=j+1)begin
    byte_(rd?(unit==2?nvr[j]:unit==1?c[lba*512+j]:a[lba*512+j]):8'h00);
    if(wr)begin if(unit==2)nvr[j]=in;else if(unit==1)c[lba*512+j]=in;else a[lba*512+j]=in;end
   end
   close;if(unit==2)begin if(rd)loads=loads+1;else saves=saves+1;end
  end
 end endtask
 // Input frame n: a key pressed, the same key released, or a mouse packet.
 task input_frame;begin
  open(1);flen[frames]=3'(frames%3+1);byte_(frames%3==2?8'h04:8'h05);
  for(m=0;m<flen[frames];m=m+1)begin
   sent[sn]=frames%3==2?{2'(m+1),8'(frames*4+m)}:{2'd0,frames%3==1&&m==0?8'hf0:8'(frames/3+1)};byte_(sent[sn][7:0]);sn=sn+1;end
  close;frames=frames+1;end endtask
 // What was delivered is a subsequence of whole frames, and each key in it is
 // also released.
 task check_input(input integer least);begin:c
  integer f,s,g,n;reg same,pressed;s=0;g=0;n=0;pressed=0;
  for(f=0;f<frames;f=f+1)begin
   same=g+flen[f]<=gn;for(m=0;m<flen[f];m=m+1)same=same&&got_in[g+m]===sent[s+m];
   if(f%3==1)check(same||!pressed,"key left pressed");if(f%3==0)pressed=same;
   if(same)begin g=g+flen[f];n=n+1;end s=s+flen[f];
  end
  check(g==gn&&n>=least,"input frames in order");end endtask
 // One key frame of n bytes, first the high ones; and the next n bytes the
 // keyboard got (0: no more came).
 integer seen=0;
 task key(input [23:0] v,input integer n);begin open(1);byte_(8'h05);for(m=n;m>0;m=m-1)byte_(v[(m-1)*8+:8]);close;repeat(200)@(negedge clk);end endtask
 task keys_are(input [23:0] v,input integer n);begin repeat(300)@(negedge clk);
  if(n==0)check(gn==seen&&!kv,"no more keys");for(m=n;m>0;m=m-1)begin check(gn>seen&&got_in[seen]==={2'd0,v[(m-1)*8+:8]},"key bytes at the menu");seen=seen+1;end end endtask
 // ---- Guest.
 reg [15:0] got;
 task io(input w,input wd,input [15:0] p,input [15:0] v);begin
  @(negedge clk);iv=1;iw=w;ww=wd;ip=p;id=v;#1;while(!ir)begin @(negedge clk);#1;end @(negedge clk);iv=0;#1;
  while(!irv)begin @(negedge clk);#1;end got=iq;if(ie!=0)begin $display("FAIL io %h error %0d",p,ie);$fatal(1);end @(negedge clk);end endtask
 task put_cmos(input [7:0] x,input [7:0] v);begin io(1,0,16'h70,x);io(1,0,16'h71,v);end endtask
 task expect_cmos(input [7:0] x,input [7:0] v);begin io(1,0,16'h70,x);io(0,0,16'h71,0);if(got[7:0]!==v)begin $display("FAIL cmos %h = %h, want %h",x,got[7:0],v);$fatal(1);end end endtask
 task check(input ok,input [511:0] what);begin if(!ok)begin $display("FAIL %0s: loads %0d saves %0d failed %b run %b",what,loads,saves,failed,run);$fatal(1);end end endtask
 task quiet;begin storage.timer=26'h0ffff00;end endtask
 task floppy(input w,input [20:0] at,input [7:0] v,input [7:0] want);begin
  @(negedge clk);fv=1;fw=w;fa=at;fd=v;#1;while(!fr)begin @(negedge clk);#1;end @(negedge clk);fv=0;#1;
  while(!frv)begin @(negedge clk);#1;end if(fe||!w&&frd!==want)begin $display("FAIL floppy %h = %h want %h error %b",at,frd,want,fe);$fatal(1);end end endtask
 // One sector of the fixed disk through the ATA registers.
 task used(input error,input [511:0] what);integer w;reg stop;begin
  stop=0;fork begin while(!stop)poll;end begin
   io(1,0,16'h1f2,1);io(1,0,16'h1f3,2);io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0);io(1,0,16'h1f7,16'h0020);
   got=16'h80;while(got[7])io(0,0,16'h3f6,0);check(error?got[0]&&!got[3]:got[3],what);
   if(!error)for(w=0;w<256;w=w+1)begin io(0,1,16'h1f0,0);check(got=={c[512+2*w+1],c[512+2*w]},what);end
   stop=1;end join end endtask
 // The guest's accesses while the image changes: they end when the machine is
 // reset (falls no longer f0).
 integer f0=0;wire dead=falls!=f0||!run;
 task gio(input w,wd,input [15:0] p,input [15:0] v);begin
  @(negedge clk);if(!dead)begin iv=1;iw=w;ww=wd;ip=p;id=v;#1;while(!ir&&!dead)begin @(negedge clk);#1;end @(negedge clk);iv=0;#1;
   while(!irv&&!dead)begin @(negedge clk);#1;end got=iq;end iv=0;end endtask
 task guest(input integer op);integer w;begin
  while(op!=0&&!dead)begin
   gio(1,0,16'h1f2,1);gio(1,0,16'h1f3,1+$urandom%2);gio(1,0,16'h1f4,0);gio(1,0,16'h1f5,0);gio(1,0,16'h1f6,16'h00a0);gio(1,0,16'h1f7,op==1?16'h0020:16'h0030);
   got=16'h80;while(got[7]&&!dead)gio(0,0,16'h3f6,0);
   for(w=0;w<256&&!dead;w=w+1)gio(op!=1,1,16'h1f0,16'hdead);
   got=16'h80;while(got[7]&&!dead)gio(0,0,16'h3f6,0);
  end end endtask
 reg [7:0] kept_c[0:1023];integer content=0,cuts=0;
 task contents;begin content=content+1;for(m=0;m<1024;m=m+1)begin c[m]=8'(m*3+m/128+content*37);kept_c[m]=c[m];end end endtask
 // way: 0 another image, 1 taken out, 2 put in.
 task change(input integer op,polls,offset,input integer way);integer l;reg stopped;begin
  l=loads;f0=falls;stopped=0;
  fork guest(op);begin
   #(offset);repeat(polls)poll;
   contents;mount(1,way==1?0:41820*512);
   repeat(3)poll;repeat(8000)@(negedge clk);
  end join
  check(falls==f0+1&&run,"one reset for a change of the fixed disk");
  check(dp==(way!=1)&&fp&&loads==l&&!failed,"images after the change");
  for(m=0;m<1024;m=m+1)check(c[m]===kept_c[m],"the new image untouched");
  expect_cmos(8'h22,8'h12);
  if(way!=1)used(0,"the new image read");
  check(falls==f0+1,"no other reset");cuts=cuts+1;
 end endtask
 // A write whose last word comes d clocks after the number of the changed image
 // starts to arrive: its request comes just before, with or just after it.
 task late(input integer d);integer w;begin
  f0=falls;
  fork begin
   gio(1,0,16'h1f2,1);gio(1,0,16'h1f3,1);gio(1,0,16'h1f4,0);gio(1,0,16'h1f5,0);gio(1,0,16'h1f6,16'h00a0);gio(1,0,16'h1f7,16'h0030);
   got=16'h80;while(got[7]&&!dead)gio(0,0,16'h3f6,0);
   for(w=0;w<255;w=w+1)gio(1,1,16'h1f0,16'hdead);
   wait(storage.command==8'h1c&&storage.channel==2&&storage.count==0);repeat(d)@(negedge clk);
   gio(1,1,16'h1f0,16'hdead);
  end begin #100000;contents;mount(1,41820*512);repeat(3)poll;repeat(6000)@(negedge clk);end join
  check(falls==f0+1&&run&&dp&&!failed,"one reset for a late write");
  for(m=0;m<1024;m=m+1)check(c[m]===kept_c[m],"a late write kept from the new image");
  cuts=cuts+1;
 end endtask
 initial begin #1600000000;$display("FAIL timeout state %0d io %b %b port %h got %h i %0d loads %0d saves %0d",storage.state,iv,ir,ip,got,i,loads,saves);$fatal(1);end
 initial begin
  for(i=0;i<512;i=i+1)nvr[i]=8'(i*7+3);nvr[10]=8'h26;nvr[11]=8'h02;for(i=0;i<1024;i=i+1)begin a[i]=8'(i*5+i/256);c[i]=8'(i*3+i/128);end
  for(i=0;i<10;i=i+1)nvr[i]=8'h01;
  repeat(5)@(negedge clk);reset=0;#1000;menu_text;
  // The BIOS arrives and the images are inserted with the reset bit set.
  status(1);bios;mount(2,512);mount(0,1474560);mount(1,41820*512);#2000;check(words==4500,"BIOS words");check(!run&&loads==0,"held in reset");
  status(0);for(i=0;i<4&&!run;i=i+1)poll;check(run&&loads==1&&saves==0&&!failed,"battery file loaded");
  for(i=14;i<64;i=i+1)expect_cmos(i,8'(i*7+3));expect_cmos(8'h0b,8'h02);expect_cmos(8'h0d,8'h80);expect_cmos(8'h08,8'h01);
  io(0,0,16'h70,0);check(got==16'h00ff,"read of 70h");io(0,0,16'h3da,0);check(got==16'h1234,"video port");
  all_options(32'h00030010);#200;check(storage.ems_fitted&&storage.drive_volume==3&&run,"memory card and drive sounds off");
  all_options(32'h0001e000);#200;check(!storage.ems_fitted&&storage.drive_volume==1,"drive sounds low");all_options(0);#200;check(!storage.ems_fitted&&storage.drive_volume==0,"options at zero");
  // Nothing changed: no save, however long the wait.
  quiet;repeat(3)poll;check(saves==0,"no change, no save");
  put_cmos(8'h20,8'h5a);put_cmos(8'h8e,8'hc3);repeat(2)poll;check(saves==0,"not yet quiet");
  // The guest leaves an address; the save must give it back.
  io(1,0,16'h70,16'h0033);quiet;fork begin repeat(3)poll;end begin wait(ca);repeat(20)@(negedge clk);io(0,0,16'h71,0);check(got[7:0]==8'(51*7+3),"index kept over a save");end join
  check(saves==1&&nvr[32]==8'h5a&&nvr[14]==8'hc3&&nvr[51]==8'(51*7+3)&&nvr[64]==8'(64*7+3)&&nvr[511]==8'(511*7+3),"saved bytes");
  check(nvr[10][6:0]==7'h26&&nvr[11]==8'h02,"saved control registers");
  quiet;repeat(3)poll;check(saves==1,"saved once");
  // Drive A dirty and the disk, with saves in between.
  fork begin while(!stop)poll;end begin
   for(i=0;i<8;i=i+1)begin
    floppy(1,21'(i*3),8'(8'ha0+i),0);put_cmos(8'h30,8'(i));quiet;repeat(100)@(negedge clk);
    // READ SECTORS, one, LBA i%2.
    io(1,0,16'h1f2,1);io(1,0,16'h1f3,1+i%2);io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0);io(1,0,16'h1f7,16'h0020);
    got=16'h80;while(got[7])io(0,0,16'h3f6,0);check(got[3],"disk data");
    for(integer w=0;w<256;w=w+1)begin io(0,1,16'h1f0,0);check(got=={c[(i%2)*512+2*w+1],c[(i%2)*512+2*w]},"disk word");end
    quiet;repeat(20000)@(negedge clk);floppy(0,21'(i*3),0,8'(8'ha0+i));floppy(0,21'(512+i),0,a[512+i]);
   end
   #3000000;quiet;#3000000;stop=1;
  end join
  check(nvr[48]==7&&saves>2&&!failed,"saves between drive accesses");for(i=0;i<8;i=i+1)check(a[i*3]==8'(8'ha0+i),"drive A written back");
  // Input the keyboard takes at once, then none for 60 frames with sectors in
  // between, then what waited.
  repeat(30)begin input_frame;repeat(200)@(negedge clk);end check(gn==sn,"all input taken");check_input(30);
  taking=0;for(i=0;i<60;i=i+1)begin input_frame;if(i%6==5)begin
   a[512]=8'(i);a[1023]=8'(i+1);stop=0;
   fork begin while(!stop)poll;end begin floppy(0,21'd1,0,a[1]);floppy(0,21'd512,0,8'(i));floppy(0,21'd1023,0,8'(i+1));stop=1;end join
  end end
  check(!failed&&gn==60,"sectors while the keyboard waits");taking=1;repeat(500)@(negedge clk);check(gn>=75&&!kv,"waiting input delivered");check_input(36);
  repeat(9)begin input_frame;repeat(200)@(negedge clk);end check_input(45);
  // Again from other lengths of the queue: the keyboard takes some bytes.
  for(i=1;i<4;i=i+1)begin
   input_frame;repeat(200)@(negedge clk);taking=0;repeat(3)input_frame;j=gn+i;taking=1;wait(gn>=j);taking=0;
   repeat(24)input_frame;taking=1;repeat(500)@(negedge clk);check(!kv&&!failed,"queue empty again");check_input(45);
  end
  // The menu: cleared in one frame of eight lines, shown with 43h (or 41h),
  // drawn line by line, hidden with 40h.
  check(!menu,"menu hidden");menu_frame(8'h22,256,8'h55);menu_frame(8'h38,2048,0);check(ons==256+2048,"picture bytes");
  for(i=0;i<2048;i=i+1)check(picture[i]===0,"picture cleared");
  menu_frame(8'h43,0,0);check(menu,"menu shown by 43h");
  for(i=0;i<8;i=i+1)menu_frame(8'(8'h20+i),256,8'(i*16+1));for(i=0;i<2048;i=i+1)check(picture[i]===8'(i/256*16+1+(i%256)*3),"picture line");
  menu_frame(8'h40,0,0);check(!menu,"menu hidden by 40h");menu_frame(8'h41,0,0);check(menu,"menu shown by 41h");menu_frame(8'h42,0,0);check(!menu,"menu hidden by 42h");
  // A key held when the menu opens is released, with its prefix, once, and a
  // key already released is not; the menu commands that follow add nothing.
  repeat(200)@(negedge clk);seen=gn;key(24'h000007,1);menu_frame(8'h43,0,0);menu_frame(8'h43,0,0);menu_frame(8'h20,256,8'h07);keys_are(24'h07f007,3);
  menu_frame(8'h40,0,0);key(24'h00f007,2);keys_are(24'h00f007,2);menu_frame(8'h43,0,0);menu_frame(8'h40,0,0);keys_are(0,0);
  key(24'h00e075,2);menu_frame(8'h41,0,0);keys_are(24'h0000e0,1);keys_are(24'h000075,1);keys_are(24'he0f075,3);menu_frame(8'h40,0,0);
  menu_frame(8'h43,0,0);menu_frame(8'h40,0,0);keys_are(0,0);
  key(24'h00e075,2);key(24'he0f075,3);menu_frame(8'h43,0,0);menu_frame(8'h40,0,0);keys_are(24'h00e075,2);keys_are(24'he0f075,3);keys_are(0,0);
  key(24'h00001c,1);key(24'h00f032,2);menu_frame(8'h43,0,0);menu_frame(8'h40,0,0);keys_are(24'h00001c,1);keys_are(24'h00f032,2);keys_are(24'h00f01c,2);keys_are(0,0);
  key(24'h000075,1);key(24'he0f075,3);menu_frame(8'h43,0,0);menu_frame(8'h40,0,0);keys_are(24'h000075,1);keys_are(24'he0f075,3);keys_are(24'h00f075,2);keys_are(0,0);
  // RAM, volume, card, speaker, IRQ, drive, write protection.
  options(64'h0,1,1,0,1,0,1,0,0);options(64'h2000,2,1,0,1,0,1,0,0);options(64'h4000,4,1,0,1,0,1,0,0);options(64'h6000,0,1,0,1,0,1,0,0);options(64'h8000,5,1,0,1,0,1,0,0);
  options(64'h20,1,2,0,1,0,1,0,0);options(64'h40,1,0,0,1,0,1,0,0);options(64'h200,1,1,1,1,0,1,0,0);options(64'h400,1,1,2,1,0,1,0,0);
  options(64'h100,1,1,0,0,0,1,0,0);options(64'h800,1,1,0,1,1,1,0,0);options(64'h1000,1,1,0,1,0,0,0,0);options(64'h2,1,1,0,1,0,1,1,0);
  options(64'h4,1,1,0,1,0,1,0,1);options(64'hffffffffffff0098,1,1,0,1,0,1,0,0);options(64'h0,1,1,0,1,0,1,0,0);
  // The board's buttons: only bit 1 is the reset, for as long as it is held.
  i=loads;j=saves;button(8'hfd);check(run,"menu button and switches");button(8'h02);check(!run,"reset button held");repeat(3)poll;check(!run,"still held");
  button(8'h00);check(run&&fp&&dp&&loads==i&&!failed,"runs again, images in place");expect_cmos(8'h30,8'h07);expect_cmos(8'h20,8'h5a);
  // A second file while the machine runs: not written, loaded at the next reset.
  j=saves;put_cmos(8'h21,8'h77);for(i=0;i<64;i=i+1)nvr[i]=8'(i+100);nvr[10]=8'h20;nvr[11]=8'h02;i=saves;mount(2,128);quiet;repeat(3)poll;check(saves==i&&run,"new file not written");
  expect_cmos(8'h21,8'h77);status(1);check(!run,"reset");status(0);for(i=0;i<4&&!run;i=i+1)poll;check(run,"runs again");expect_cmos(8'h21,8'd133);
  // Reset without a new file: the bytes stay as the guest left them.
  put_cmos(8'h21,8'h99);i=loads;status(1);status(0);#1000;check(run&&loads==i,"no reload");expect_cmos(8'h21,8'h99);
  // File removed: nothing is asked for.
  mount(2,0);put_cmos(8'h22,8'h12);quiet;repeat(300)@(negedge clk);check(!storage.host_write&&!storage.host_read,"no sector asked for");i=saves;repeat(3)poll;check(saves==i&&!failed,"no file");
  check(menus>3,"menu text read between sectors");
  // The fixed disk image: idle, reading and writing.
  for(i=0;i<3;i=i+1)begin change(0,i,100,0);change(0,i,700,1);change(0,i,300,2);end
  for(i=0;i<CUTS;i=i+1)begin change(1+i%2,$urandom%4,$urandom%160000,0);if(i%5==4)begin change(1+i/5%2,$urandom%4,$urandom%160000,1);change(0,0,100,2);end end
  for(i=0;i<64;i=i+1)late(i);
  // A floppy sector not yet written back stays through it.
  stop=0;fork begin while(!stop)poll;end begin floppy(1,21'd5,8'h6b,0);stop=1;end join
  change(0,0,100,0);check(a[5]==8'h6b,"floppy sector written back");
  // What does not reset the machine: a floppy, the battery file, and no fixed
  // disk image where there was none.
  mount(1,0);wait(!run);wait(run);#3000;f0=falls;mount(0,1474560);mount(0,0);mount(0,1474560);mount(1,0);mount(1,5000000);mount(2,512);mount(2,0);repeat(8000)@(negedge clk);check(falls==f0&&run&&!dp&&fp,"no reset");
  mount(1,41820*512);wait(!run);wait(run);f0=falls;mount(1,5000000);repeat(8000)@(negedge clk);check(falls==f0+1&&run&&!dp,"an image of another size takes the disk out");
  // Put in with the reset held: one start.
  status(1);f0=falls;mount(1,41820*512);repeat(8000)@(negedge clk);status(0);repeat(8000)@(negedge clk);check(run&&falls==f0&&dp,"one start");
  // The BIOS and the DSP program in one file, with some bytes more; then a
  // file that ends inside the program; then the BIOS alone.
  check(!sv&&sbytes==0,"no DSP program yet");
  file(131072+4096+6);check(words==65536&&sbytes==4096&&sbad==0&&sv&&!failed,"DSP program after the BIOS");for(i=0;i<4&&!run;i=i+1)poll;check(run&&sv,"runs with the program");
  file(131072+4094);check(words==65536&&sbytes==4094&&sbad==0&&!sv&&!failed,"DSP program cut short");
  file(131072);check(words==65536&&sbytes==0&&!sv&&!failed,"BIOS alone");for(i=0;i<4&&!run;i=i+1)poll;check(run&&!sv,"runs without the program");
  if(CDROM!=0)begin
   check(storage.CONF_LEN==$bits(storage.CONF_CD)/8&&storage.CONF_LEN>$bits(storage.CONF)/8,"menu text with the disc");
   // The features: 80h, then 00000200h.
   open(1);byte_(8'h80);byte_(0);check(in===8'h80,"features");byte_(0);check(in===8'h00,"features");byte_(0);check(in===8'h00,"features");
   byte_(0);check(in===8'h02,"features");byte_(0);check(in===8'h00,"features");close;
   mount(2,512);status(1);status(0);for(i=0;i<4&&!run;i=i+1)poll;check(run&&fp&&dp&&!failed,"three images");
   i=loads;mount(3,123456);#3000;check(run&&fp&&dp&&storage.clock_present&&!storage.clock_load&&!failed,"an image in slot 3");
   open(0);byte_(8'h55);byte_(8'h43);close;mount(1,700000000);#3000;check(run&&fp&&dp&&d40==0&&!failed,"a disc image");
   stop=0;fork begin while(!stop)poll;end begin
    io(1,0,16'h1f2,1);io(1,0,16'h1f3,2);io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0);io(1,0,16'h1f7,16'h0020);
    got=16'h80;while(got[7])io(0,0,16'h3f6,0);check(got[3],"disk data with a disc");
    for(integer w=0;w<256;w=w+1)begin io(0,1,16'h1f0,0);check(got=={c[512+2*w+1],c[512+2*w]},"disk word with a disc");end
    floppy(0,21'd513,0,a[513]);stop=1;
   end join
   mount(1,0);#3000;check(dp&&fp&&!failed,"the disc removed");
   mount(1,0);wait(!run);wait(run);check(!dp&&fp,"the fixed disk removed");
   open(0);byte_(8'h55);byte_(8'h03);close;mount(1,41820*512);#3000;check(!dp,"a disc image as long as a disk");
   open(0);byte_(8'h55);byte_(8'h01);close;mount(1,41820*512);wait(!run);wait(run);check(dp&&!d40,"the fixed disk again");
   mount(1,0);#3000;check(dp,"the disc removed, the disk stays");
   open(0);byte_(8'h55);byte_(8'h03);close;mount(1,0);#3000;check(dp,"no disc image");
   // A disc in and out while the guest uses the fixed disk: no reset, and the
   // disk still reads. Then the fixed disk itself, changed after its use.
   status(8'h07);status(8'h06);#2000;check(run,"run before the disc");
   f0=falls;used(0,"the fixed disk before the disc");
   open(0);byte_(8'h55);byte_(8'h43);close;mount(1,700000000);#3000;used(0,"the fixed disk with a disc");
   mount(1,0);#3000;check(dp,"the disc out, the disk stays");used(0,"the fixed disk after the disc is out");
   open(0);byte_(8'h55);byte_(8'h43);close;mount(1,700000000);#3000;used(0,"the fixed disk with the disc again");
   mount(1,0);#3000;check(dp,"the disc out again");used(0,"the fixed disk after the disc is out again");
   check(falls==f0,"no reset for a disc");mount(3,123456);#3000;used(0,"the fixed disk with an ISO disc");mount(3,0);#3000;used(0,"the fixed disk after the ISO disc is out");
   open(0);byte_(8'h55);byte_(8'h01);close;f0=falls;mount(1,41820*512);wait(!run);wait(run);used(0,"the fixed disk after its change");check(falls==f0+1,"one reset");
   // Every order of putting in and taking out. fh, fc: what the
   // microcontroller holds. Taking one out with both in is the same
   // commands for either, so the bench keeps every case the microcontroller
   // may be in (can[]: bit 1 of the index a fixed disk image, bit 0 a disc):
   // the core must have the disk while any of them has its image, and
   // always while the microcontroller really holds it.
   begin:orders
    integer n,e,seed,k;reg fh,fc,again;reg can[0:3],now[0:3];integer counts[0:5];integer kept;
    fh=1;fc=0;seed=286;kept=0;for(n=0;n<6;n=n+1)counts[n]=0;
    for(k=0;k<4;k=k+1)can[k]=k==2||k==0;
    for(n=0;n<600;n=n+1)begin
     // The six cases in turn first, then at random.
     e=n<12?(n%6):({$random(seed)}%6);
     for(k=0;k<4;k=k+1)now[k]=0;f0=falls;
     // Two images in: which one goes is not known, and there is no reset.
     again=e==0||((e==3?fc:e==4&&fh)&&!can[3]&&can[2]);
     case(e)
      0:begin open(0);byte_(8'h55);byte_(8'h01);close;mount(1,41820*512);fh=1;for(k=0;k<4;k=k+1)if(can[k])now[k|2]=1;end
      1:begin open(0);byte_(8'h55);byte_(n[0]?8'h43:8'h03);close;mount(1,n[1]?700000000:41820*512);fc=1;for(k=0;k<4;k=k+1)if(can[k])now[k|1]=1;end
      2:begin open(0);byte_(8'h55);byte_(8'h03);close;mount(1,0);fc=0;for(k=0;k<4;k=k+1)if(can[k])now[k&2]=1;end   // a sheet that cannot be read
      3,4:if(e==3?fc:fh)begin
       mount(1,0);if(e==3)fc=0;else fh=0;
       if(can[1]||can[2])now[0]=1;if(can[3])begin now[1]=1;now[2]=1;end
      end else for(k=0;k<4;k=k+1)now[k]=can[k];
      default:begin open(0);byte_(8'h55);byte_(8'h00);close;mount(0,1474560);for(k=0;k<4;k=k+1)now[k]=can[k];end      // another floppy
     endcase
     for(k=0;k<4;k=k+1)can[k]=now[k];
     counts[e]=counts[e]+1;
     #1500;if(again)begin check(!run,"stopped by the change");wait(run);end
     repeat(50)@(negedge clk);check(falls==f0+again,"resets in an order");
     if(!can[{fh,fc}])begin $display("FAIL order %0d: the bench lost the case",n);$fatal(1);end
     if(dp!==(can[2]||can[3])||(fh&&!dp)||(dp&&d40)||!fp||!run||failed)begin
      $display("FAIL order %0d, case %0d: disk %b, held %b %b",n,e,dp,fh,fc);$fatal(1);end
     if(dp&&!fh)kept=kept+1;
     // The fixed disk still gives its own sectors.
     if(dp&&fh&&n%16==15)begin
      // Used images were changed since the last reset.
      status(8'h07);status(8'h06);#2000;check(run,"run after the reset");
      stop=0;fork begin while(!stop)poll;end begin
       io(1,0,16'h1f2,1);io(1,0,16'h1f3,1+n[4]);io(1,0,16'h1f4,0);io(1,0,16'h1f5,0);io(1,0,16'h1f6,16'h00a0);io(1,0,16'h1f7,16'h0020);
       got=16'h80;while(got[7])io(0,0,16'h3f6,0);check(got[3],"disk data in an order");
       for(integer w=0;w<256;w=w+1)begin io(0,1,16'h1f0,0);check(got=={c[n[4]*512+2*w+1],c[n[4]*512+2*w]},"disk word in an order");end
       stop=1;
      end join
     end
    end
    check(counts[3]>20&&counts[4]>20&&kept>0,"orders tried");
    $display("orders: %0d, of them the disk kept with its image taken out %0d",n,kept);
   end
   check(loads==i&&!failed,"battery file not loaded again");
  end
  $display("PASS SiDi battery file: %0d changes of the fixed disk, %0d loads, %0d saves, %0d menu texts%0s",cuts,loads,saves,menus,CDROM!=0?", with the disc":"");$finish;
 end
endmodule
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);assign outclk=inclk[0];endmodule
