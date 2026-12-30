// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_slow_devices against the modules it replaces (pcs286_io_control with
// the M5L8042-243P and the IOC02, pcs286_keyboard_select, pcs286_ps2_mouse):
// the same host accesses, key and mouse events to both, and the same status,
// data, lines and interrupts required once both are at rest.
// Each side has its own handshakes. A service tick lasts TICK clocks.
// +seed, +steps (random part), +part (0 controller and IOC02, 1 random, 2 long
// times, 3 keyboard, 4 mouse).
module slow_kbc_diff_tb;
 localparam integer TICK=4;
 reg clk=0,reset=1;always #5 clk=!clk;
 reg [7:0] div=0;always @(posedge clk)div<=div==TICK-1?0:div+1'b1;
 
 // Long waits run with a tick every second clock: the program still has
 // more than one pass of its main loop between two ticks of its timer.
 reg fast=0;wire tick=fast?div[0]:div==0;
 // ---- Side a: the modules.
 reg av=0,aw=0;reg [15:0] ap=0;reg [7:0] ad=0;wire ar,arv;wire [15:0] aq;wire [1:0] ae;
 wire a_a20,a_rst,a_irq1,a_irq12,inh,ainh;wire [7:0] a_p2;
 wire krv,krr,ktv,ktr,mrv,mrr,mtv,mtr;wire [7:0] krd,ktd,mrd,mtd;
 reg ev=0;wire er;reg [7:0] ed=0;reg me=0;reg [2:0] mb=0;reg [8:0] mx=0,my=0;
 pcs286_io_control #(.GUEST_SAFE(1),.KEYBOARD_ENABLE(1),.KBC_83_COMPAT(1),.KBC_INDEPENDENT_INPUT(1),.AUX_ENABLE(1)) control(.clk(clk),.reset(reset),.service_tick(tick),
  .req_valid(av),.req_ready(ar),.req_write(aw),.req_word(1'b0),.req_debug(1'b0),.req_port(ap),.req_wdata({8'h0,ad}),
  .rsp_valid(arv),.rsp_ready(1'b1),.rsp_rdata(aq),.rsp_error(ae),.a20(a_a20),.reset_level(a_rst),.irq1(a_irq1),.irq12(a_irq12),
  .keyboard_inhibited(inh),.aux_inhibited(ainh),.ioc_selector(),.ioc_data(),.ioc_control(),.kbc_status(),.kbc_command(),.kbc_output(),.vendor_p2(a_p2),
  .keyboard_rx_valid(krv),.keyboard_rx_data(krd),.keyboard_rx_ready(krr),.keyboard_tx_valid(ktv),.keyboard_tx_data(ktd),.keyboard_tx_ready(ktr),
  .aux_rx_valid(mrv),.aux_rx_data(mrd),.aux_rx_ready(mrr),.aux_tx_valid(mtv),.aux_tx_data(mtd),.aux_tx_ready(mtr));
 pcs286_ps2_mouse #(.BAT_TICKS(297000)) mouse(.clk(clk),.reset(reset),.tick(tick),.inhibited(ainh),.command_valid(mtv),.command_ready(mtr),.command_data(mtd),
  .event_valid(me),.event_buttons(mb),.event_dx(mx),.event_dy(my),.data_valid(mrv),.data_ready(mrr),.data(mrd),.reporting());
 pcs286_keyboard_select #(.POR_TICKS(148500),.BAT_TICKS(297000),.COMPACT(1)) keyboard(.clk(clk),.reset(reset),.tick(tick),.inhibited(inh),
  .command_valid(ktv),.command_ready(ktr),.command_data(ktd),.event_valid(ev),.event_ready(er),.event_data(ed),
  .data_valid(krv),.data_ready(krr),.data(krd),.scanning(),.leds());
 // ---- Side b: the microcontroller.
 reg bv=0;wire b_idle,b_done;wire [7:0] bq,b_p2;wire b_a20,b_rst,b_irq1,b_irq12;reg iv=0;wire ir;reg [1:0] ik=0;reg [7:0] id=0;
 wire b_go=bv&&b_idle;
 pcs286_slow_devices #(.FDC_ENABLE(0)) dut(.clk(clk),.reset(reset),.service_tick(tick),
  .access(b_go),.writing(aw),.debug(1'b0),.floppy(1'b0),.address(ap[3:0]),.wdata(ad),.idle(b_idle),.done(b_done),.rdata(bq),
  .a20(b_a20),.reset_level(b_rst),.irq1(b_irq1),.irq12(b_irq12),.p2(b_p2),
  .input_valid(iv),.input_ready(ir),.input_kind(ik),.input_data(id),.irq6(),.dreq(),
  .dack_valid(1'b0),.dack_type(2'b0),.dack_wdata(8'h0),.dack_done(),.dack_rdata(),.dack_end(1'b0),.dack_tc(1'b0),
  .media_present(1'b0),.media_720(1'b0),.media_writable(1'b0),.media_valid(),.media_ready(1'b0),.media_address(),.media_write(),.media_wdata(),
  .media_rsp_valid(1'b0),.media_rsp_ready(),.media_rdata(8'h0),.media_error(1'b0));
 // ---- Lines: edges and pulse lengths.
 integer a_resets=0,b_resets=0,a_width=0,b_width=0,b_width_max=0,a_a20s=0,b_a20s=0,a_i1=0,b_i1=0,a_i12=0,b_i12=0;
 reg [3:0] la=0,lb=0;
 always @(posedge clk)begin
  la<={a_a20,a_rst,a_irq1,a_irq12};lb<={b_a20,b_rst,b_irq1,b_irq12};
  if(!reset)begin
   if(a_rst&&!la[2])a_resets=a_resets+1;if(b_rst&&!lb[2])begin b_resets=b_resets+1;b_width=0;end
   if(b_rst)b_width=b_width+1;
   if(!b_rst&&lb[2]&&b_width<6*TICK)begin $display("FAIL reset pulse %0d clocks",b_width);$fatal(1);end
   if(a_a20&&!la[3])a_a20s=a_a20s+1;if(b_a20&&!lb[3])b_a20s=b_a20s+1;
   if(a_irq1&&!la[1])a_i1=a_i1+1;if(b_irq1&&!lb[1])b_i1=b_i1+1;
   if(a_irq12&&!la[0])a_i12=a_i12+1;if(b_irq12&&!lb[0])b_i12=b_i12+1;
  end
 end
 // ---- Host accesses to both.
 reg [15:0] h0,h1,h2,h3;reg [7:0] ra,rb;reg ha,hb;integer waited,longest_wait=0;
 task lapse(input integer ticks);begin fast=1;repeat(2*ticks)@(posedge clk);fast=0;end endtask
 task bus(input w,input [15:0] p,input [7:0] d);begin
  if(w)begin h3=h2;h2=h1;h1=h0;h0={p[7:0],d};end
  @(negedge clk);av=1;bv=1;aw=w;ap=p;ad=d;ha=0;hb=0;waited=0;
  while(!ha||!hb)begin
   #1;if(bv&&b_idle&&b_go)begin @(posedge clk);end else @(posedge clk);
   waited=waited+1;if(waited>5000)begin $display("FAIL bus hangs %b %b",ha,hb);$fatal(1);end
  end
 end endtask
 // Acceptance and answers, each side on its own.
 always @(posedge clk)begin
  if(av&&ar)av<=0;
  if(bv&&b_idle)bv<=0;
  if(arv&&!ha)begin ra=aq[7:0];ha=1;if(ae!=0)begin $display("FAIL error %0d",ae);$fatal(1);end end
  if(b_done&&!hb)begin rb=bq;hb=1;end
 end
 integer i,j,k,r,seed,steps,part;reg [7:0] c;integer step=0,compared=0,bytes=0,packets=0;
 task die(input [8*20:1] what);begin
  $display("last commands: %h %h %h %h, i %0d j %0d k %0d",h3,h2,h1,h0,i,j,k);
  $display("FAIL step %0d %0s: port %h read %h/%h lines %b/%b p2 %h/%h irq edges %0d/%0d %0d/%0d resets %0d/%0d",step,what,ap,ra,rb,la,lb,a_p2,b_p2,a_i1,b_i1,a_i12,b_i12,a_resets,b_resets);$fatal(1);
 end endtask
 task rd(input [15:0] p);begin bus(0,p,8'h00);compared=compared+1;if(ra!==rb)die("read");end endtask
 task quiet(input integer n);repeat(n)@(posedge clk);endtask
 // Both at rest: the same status, lines and count of interrupts.
 task settle(input integer n);begin
  quiet(n);rd(16'h64);
  if(la!==lb||a_p2!==b_p2||a_i1!==b_i1||a_i12!==b_i12||a_resets!==b_resets||a_a20s!==b_a20s)die("lines");
 end endtask
 integer rest=1600;
 task drain;integer n;begin
  n=0;settle(rest);
  while(ra[0]&&n<40)begin rd(16'h60);bytes=bytes+1;n=n+1;settle(rest);end
 end endtask
 task cmd(input [7:0] c);begin settle(rest);bus(1,16'h64,c);end endtask
 task data(input [7:0] c);begin settle(rest);bus(1,16'h60,c);end endtask
 task ask(input [7:0] c);begin cmd(c);drain;end endtask
 task cmd2(input [7:0] c,input [7:0] d);begin cmd(c);data(d);end endtask
 task kbd(input [7:0] c);begin data(c);if(c>=8'hf5&&c<=8'hfa&&c!=8'hf9||c==8'hf9)quiet(40000);drain;end endtask
 task aux(input [7:0] c);begin cmd2('hd4,c);drain;end endtask
 task key(input [7:0] c);reg da,db;integer n;begin
  @(negedge clk);ev=1;ed=c;iv=1;ik=0;id=c;da=0;db=0;n=0;
  while(!da||!db)begin
   #1;if(ev&&er)da=1;if(iv&&ir)db=1;@(negedge clk);if(da)ev=0;if(db)iv=0;
   n=n+1;
   // A full buffer: the host takes bytes, and opens the interface.
   if(n==20000)drain;
   if(n>40000)begin cmd('hae);cmd2('hd1,'hdf);drain;data('hf4);drain;n=0;end
  end
 end endtask
 task press(input e0,input [7:0] c);begin if(e0)key('he0);key(c);end endtask
 task release_key(input e0,input [7:0] c);begin if(e0)key('he0);key('hf0);key(c);end endtask
 task byte_in(input [1:0] k,input [7:0] v);reg db;begin
  @(negedge clk);iv=1;ik=k;id=v;db=0;while(!db)begin #1;if(ir)db=1;@(negedge clk);end iv=0;
 end endtask
 task move(input [2:0] b,input [8:0] x,input [8:0] y);begin
  byte_in(1,{2'b0,y[8],x[8],1'b0,b});byte_in(2,x[7:0]);byte_in(3,y[7:0]);
  @(negedge clk);me=1;mb=b;mx=x;my=y;@(negedge clk);me=0;
 end endtask
 // The mouse sample period may end between the two sides' clocks: packets are
 // compared after it.
 task moved(input [2:0] b,input [8:0] x,input [8:0] y);begin move(b,x,y);quiet(5400*TICK);drain;end endtask
 function automatic integer rnd(input integer n);begin r=$urandom(seed);seed=seed+1;rnd=(r>>4)&32'h7ffffff;rnd=rnd%n;end endfunction
 task boot;begin
  settle(2000);quiet(40000);settle(100);
  cmd('haa);drain;
  cmd2('h60,'h45);ask('h20);
 end endtask
 task power_on;begin
  // The keyboard's test: 445.5 ms.
  lapse(445500+400);quiet(30000);cmd('hae);drain;
 end endtask
 task directed;begin
  // Commands, with the ones the BIOS 1.42 sends and those with no effect.
  for(i=0;i<256;i=i+1)begin
   c=8'(i);
   if(c<'h60||c>'h7f)begin
    case(c)8'h84,8'ha5,8'hd1,8'hd2,8'hd3,8'hd4:begin end
     default:begin cmd(c);quiet(200);drain;end endcase
   end
   if(c==8'haa||c==8'had||c==8'ha7)begin ask('h20);cmd('hae);cmd('ha8);ask('h20);end
  end
  for(i='h61;i<'h80;i=i+1)cmd2(8'(i),8'(i*37+5));
  for(i='h21;i<'h40;i=i+1)ask(8'(i));
  for(i=0;i<256;i=i+1)begin cmd2('h60,8'(i));ask('h20);ask('hd0);ask('he0);end
  cmd2('h60,'h47);drain;
  for(i=0;i<256;i=i+7)begin cmd2('hd1,8'(i)|8'h01);ask('hd0);ask('he0);ask('h80);cmd2('h84,8'(i));ask('h80);end
  cmd2('hd1,'hdf);cmd2('h84,'hfc);drain;
  // A command drops the one that waits for data; A5h until 00h.
  cmd('h60);cmd('hd1);data('hcf);cmd('ha5);data(1);data(2);data(0);data('hee);drain;
  cmd('hd1);cmd('h20);drain;data('hee);drain;
  // Reset through the output port and by pulses, with A20.
  cmd2('hd1,'hde);settle(rest);cmd2('hd1,'hdf);settle(rest);cmd2('hd1,'hdd);settle(rest);cmd2('hd1,'hdf);
  for(i='hf0;i<'h100;i=i+1)begin cmd(8'(i));quiet(4000);settle(100);end
  // D2h and D3h, IRQ1 and IRQ12 with the enable bits changed under a byte.
  cmd2('hd2,'h5a);settle(rest);cmd2('h60,'h44);settle(rest);cmd2('h60,'h45);drain;
  cmd2('hd3,'ha5);settle(rest);ask('hd0);cmd2('hd3,'h66);cmd2('h60,'h45);settle(rest);cmd2('h60,'h47);drain;
  cmd2('hd2,'h11);quiet(4000);cmd2('hd3,'h22);drain;
  // IOC02.
  for(i=0;i<64;i=i+1)begin bus(1,16'h68,8'(rnd(256)));rd(16'h68);bus(1,16'h6a,8'(rnd(256)));rd(16'h6a);rd(16'h68);if(i[1:0]==0)bus(1,16'h6c,8'(i));end
  report;
 end endtask
 task report;$display("PASS part %0d: %0d reads, %0d bytes, %0d/%0d IRQ1, %0d/%0d IRQ12, %0d resets",part,compared,bytes,a_i1,b_i1,a_i12,b_i12,a_resets);endtask
 // The keyboard: every command, every option, the three sets.
 task keyboard_part;begin
  cmd2('h60,'h47);
  kbd('hff);lapse(297000+400);quiet(40000);drain;
  kbd('hee);kbd('hf2);kbd('hfe);kbd('hed);kbd('h02);kbd('hed);kbd('h12);kbd('h07);kbd('hf3);kbd('h80);kbd('h00);kbd('hf0);kbd(0);kbd('hf0);kbd(4);kbd(2);
  for(i='h80;i<'h100;i=i+1)if(i!='hff)begin kbd(8'(i));if(i=='hed||i=='hf3||i=='hf0||i>='hfb)kbd('hf4);end
  for(j=0;j<2;j=j+1)begin
   cmd2('h60,j?8'h47:8'h07);
   for(k=1;k<=3;k=k+1)begin
    kbd('hf0);kbd(8'(k));
    for(i=0;i<256;i=i+1)if(i!='he0&&i!='he1&&i!='hf0&&(i<'h88||i[3:0]==3))begin press(0,8'(i));release_key(0,8'(i));drain;if(i!='h77||k!=3)begin press(1,8'(i));release_key(1,8'(i));drain;end end
    key('he1);key('h14);key('h77);key('he1);key('hf0);key('h14);key('hf0);key('h77);drain;
   end
  end
  // Key types.
  kbd('hf0);kbd(3);
  for(i='hf7;i<='hfa;i=i+1)begin kbd(8'(i));press(0,'h1c);release_key(0,'h1c);press(0,'h12);release_key(0,'h12);press(1,'h75);release_key(1,'h75);drain;end
  kbd('hf6);kbd('hfb);kbd('h12);kbd('h84);kbd('h04);kbd('h90);kbd('hfc);kbd('h1c);kbd('h62);kbd('hfd);kbd('h1b);kbd('hf4);
  for(i=0;i<'h85;i=i+1)begin press(0,8'(i));release_key(0,8'(i));drain;end
  kbd('hf0);kbd(2);
  // Buffer: 16 bytes while the clock is low, then the event waits.
  cmd('had);for(i=0;i<8;i=i+1)begin press(0,8'(8'h15+i));release_key(0,8'(8'h15+i));if(i==4)i=8;end
  settle(rest);cmd('hae);drain;
  // Disabled scanning.
  kbd('hf5);press(0,'h1c);release_key(0,'h1c);drain;kbd('hf4);press(0,'h1c);release_key(0,'h1c);drain;
  report;
 end endtask
 // The mouse: every command, rates, resolutions.
 task mouse_part;begin
  cmd2('h60,'h47);
  aux('hff);lapse(297000+400);quiet(40000);drain;
  for(i=0;i<256;i=i+1)if(i!='hff&&i!='hee&&i!='hf0)begin aux(8'(i));if(i=='hf3)aux(100);if(i=='he8)aux(3);end
  // FEh repeats answers of four bytes, two and one.
  aux('hf6);aux('he9);aux('hfe);aux('hfe);aux('hf2);aux('hfe);aux('heb);aux('hfe);aux('hf6);aux('hfe);
  for(i=0;i<256;i=i+1)begin aux('hf3);aux(8'(i));if(i!=10&&i!=20&&i!=40&&i!=60&&i!=80&&i!=100&&i!=200)aux(200);aux('he9);end
  aux('hee);for(i=0;i<255;i=i+5)aux(8'(i));aux('hfe);aux('hec);aux('hf2);
  aux('hf0);move(1,5,9'h1f3);aux('heb);aux('heb);move(6,9'h100,9'h0ff);move(6,9'h100,9'h0ff);aux('he9);aux('heb);aux('hea);
  aux('hf3);aux(200);aux('hf4);packets=bytes;
  for(i=-7;i<8;i=i+1)begin moved(3'(i),9'(i),9'(-i));end
  // And a packet.
  aux('hfe);
  aux('he7);
  for(i=-7;i<8;i=i+1)begin moved(3'(i),9'(i),9'(3-i));end
  moved(0,9'h07f,9'h181);moved(0,9'h080,9'h180);moved(0,9'h0ff,9'h100);moved(0,9'h100,9'h001);moved(0,0,0);
  // Two movements in one sample period, over the limit: the first packet
  // starts the period.
  move(0,1,1);quiet(1000*TICK);move(0,9'h0c0,9'h140);move(0,9'h0c0,9'h140);quiet(5400*TICK);drain;quiet(5400*TICK);drain;
  // 35 packets of three bytes at least: the mouse did report.
  if(bytes-packets<105)begin $display("FAIL only %0d bytes of packets",bytes-packets);$fatal(1);end
  aux('he6);aux('he8);aux(1);aux('he9);
  // Disabled interface: the packet waits.
  cmd('ha7);move(1,3,3);quiet(5400*TICK);settle(rest);cmd('ha8);drain;
  cmd2('hd1,'hd7);move(0,3,3);quiet(5400*TICK);settle(rest);cmd2('hd1,'hdf);drain;
  cmd2('hd1,'h9f);press(0,'h1c);release_key(0,'h1c);settle(rest);cmd2('hd1,'hdf);drain;
  // Both devices with a byte: the keyboard goes first.
  cmd('had);cmd('ha7);press(0,'h1c);move(0,1,1);quiet(5400*TICK);cmd2('h60,'h47);drain;release_key(0,'h1c);drain;
  // FFh leaves the wrap mode.
  aux('hee);aux('h12);aux('hff);lapse(297000+400);quiet(40000);drain;aux('he9);
  report;
 end endtask
 // Times: an answer nobody reads, a device in its test, repeats.
 task times;begin
  cmd2('hd2,'h77);settle(rest);data('hee);lapse(26000);settle(100);drain;
  cmd('ha8);cmd2('hd2,'h77);settle(rest);cmd2('hd4,'hf2);lapse(26000);settle(100);drain;
  kbd('hff);data('hf4);quiet(15500*TICK);settle(100);drain;lapse(297000);drain;
  cmd2('h60,'h47);aux('hff);cmd2('hd4,'hf4);quiet(15500*TICK);settle(100);drain;lapse(297000);drain;
  cmd2('hd1,'hd7);cmd2('hd4,'hf4);quiet(15500*TICK);settle(100);drain;cmd2('hd1,'hdf);
  // Repeats at the default rate and the fastest one, sets 2 (translated), 1
  // and 3: the counts at half a period.
  for(k=1;k<=3;k=k+1)for(j=0;j<2;j=j+1)begin
   kbd('hf0);kbd(8'(k));kbd('hf3);kbd(j?8'h00:8'h2b);
   if(j)press(1,'h75);else press(0,'h1c);drain;
   lapse(j?250000+33360*3/2:500000+91740/2);drain;
   // The second fast repeat waited for the first read: a new half period.
   if(j)lapse(33360/2);
   for(i=0;i<3;i=i+1)begin lapse((j?33360:91740)-rest*3/TICK);drain;end
   if(j)release_key(1,'h75);else release_key(0,'h1c);drain;lapse(300000);drain;
  end
  report;
 end endtask
 task random_step;begin
  case(rnd(24))
   0:begin c=8'(rnd(256));if(c<8'hf0||c==8'hff)cmd(c);end
   1:cmd2('h60,8'h40|8'(rnd(8)));
   2:cmd2(8'(8'h60+rnd(32)),8'(rnd(256))&8'hef);
   3:cmd2('hd1,8'(rnd(256))|8'h49);
   4:cmd2(8'(8'hd2+rnd(2)),8'(rnd(256)));
   5:cmd2('h84,8'(rnd(256)));
   6:cmd(8'(8'hf0+rnd(8)*2+1));
   7:cmd(8'(8'h20+rnd(32)));
   8:cmd(rnd(2)?8'hae:8'had);
   9:cmd(rnd(2)?8'ha8:8'ha7);
   10,11:begin c=8'(rnd(256));if(c!=8'hff)begin data(c);if(c>=8'hf5)quiet(40000);end end
   12:begin data('hf0);drain;data(8'(rnd(4)));end
   13:begin data(8'(8'hf4+rnd(7)));quiet(40000);end
   14:begin c=8'(8'he6+rnd(25));if(c!=8'hff)cmd2('hd4,c);end
   15:begin cmd2('hd4,'hf3);drain;cmd2('hd4,rnd(3)?8'd200:8'd100);end
   16:cmd2('hd4,rnd(2)?8'hf4:8'hea);
   17,18:begin move(3'(rnd(8)),9'(rnd(512)),9'(rnd(512)));quiet(11000*TICK);end
   19:begin lapse(26000);end
   default:begin c=8'(8'h10+rnd(8'h70));if(rnd(2))press(rnd(4)==0&&c!='h77,c);else release_key(rnd(4)==0&&c!='h77,c);end
  endcase
  if(rnd(8)==0)begin cmd('hae);cmd('ha8);cmd2('hd1,'hdf);data('hf4);end
  if(rnd(4)!=0)drain;else settle(rest);
 end endtask
 initial begin
  if(!$value$plusargs("seed=%d",seed))seed=1;
  if(!$value$plusargs("steps=%d",steps))steps=2000;
  if(!$value$plusargs("part=%d",part))part=0;
  repeat(5)@(negedge clk);reset=0;
  boot;power_on;
  if(part==0)directed;
  else if(part==2)times;
  else if(part==3)keyboard_part;
  else if(part==4)mouse_part;
  else begin
   for(step=1;step<=steps;step=step+1)random_step;
   $display("PASS random seed: %0d steps, %0d reads, %0d bytes, %0d IRQ1, %0d IRQ12, %0d resets",steps,compared,bytes,a_i1,a_i12,a_resets);
  end
  $finish;
 end
endmodule
