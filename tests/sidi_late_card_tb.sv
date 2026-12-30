// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// A memory card slower than the storage module's limit. The microcontroller
// asks which sector is wanted, works with the card, and moves 512 bytes that
// carry no address: a sector that comes after the limit must not be taken for
// the next request, nor the next request's data be written in its place.
// Each case: a first request, one or two limits gone by, and a second request
// for another drive or another sector. The limit's counter is moved forward.
// Then the same with the image changed in place of the limit, and transfers
// that end before the sector does, and requests that the guest gives up.
// An answer is taken only by who waits for it, as the controllers do.
`timescale 1ns/1ps
module sidi_late_card_tb;
 reg clk=0;always #10 clk=!clk;reg reset=0;initial #1 reset=1;
 reg sck=1,mosi=0,su_n=1;wire miso,run,failed,fp,dp;
 reg fv=0,fw=0;reg [20:0] fa=0;reg [7:0] fd=0;wire fr,frv,fe;wire [7:0] frd;
 reg frr=0,brr=0;reg [7:0] got=0;reg bv=0,bw=0;reg [31:0] bl=0;wire br,brv,be,blv;wire [7:0] bri,bli;wire [15:0] bld;
 // Contents: a byte for each drive, sector, place and version.
 function [7:0] data(input [1:0] u,input integer l,i,g);data=8'(i*7+i/256*3+l*31+u*101+g*59+17);endfunction
 integer gen[0:1][0:7];                       // the version each image must end with
 reg [7:0] card[0:1][0:4095];integer now=0,m,part;    // now: the version the guest writes
 pcs286_sidi_storage #(.SLOW_ENGINE(2),.CDROM(1)) s(.clk(clk),.reset(reset),.slow_tick(1'b0),.sck(sck),.mosi(mosi),.ss_data_n(1'b1),.ss_osd_n(1'b1),.ss_user_n(su_n),.miso(miso),.run(run),.failed(failed),
  .load_ready(1'b1),.key_ready(1'b1),.floppy_present(fp),.floppy_valid(fv),.floppy_write(fw),.floppy_ready(fr),.floppy_address(fa),.floppy_wdata(fd),
  .floppy_rsp_valid(frv),.floppy_rsp_ready(frr),.floppy_rdata(frd),.floppy_error(fe),.disk_present(dp),.block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),
  .block_read_index(bri),.block_read_data({data(1,bl,2*bri+1,now),data(1,bl,2*bri,now)}),.block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),
  .block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be),.battery_busy(1'b0),.battery_changed(1'b0),.battery_index(6'd0),.battery_q(8'd0),.cd_hold(1'b0),.cd_reply(8'd0));
 // ---- Microcontroller.
 integer bad=0,cases=0,k,j;reg [7:0] in;reg rd,wr;reg [1:0] unit;reg [31:0] lba;
 task byte_(input [7:0] o);for(k=7;k>=0;k=k-1)begin sck=0;mosi=o[k];#60;in[k]=miso;sck=1;#60;end endtask
 task open;begin #100;su_n=0;#100;end endtask task close;begin #100;su_n=1;#600;end endtask
 task mount(input [7:0] n,input [31:0] size);begin open;byte_(8'h1d);for(j=0;j<8;j=j+1)byte_(j<4?size[8*j+:8]:8'h00);close;open;byte_(8'h1c);byte_(n);close;end endtask
 task ask;begin open;byte_(8'h16);byte_(0);{wr,rd}=in[1:0];byte_(0);unit=in[1:0];for(j=3;j>=0;j=j-1)begin byte_(0);lba[8*j+:8]=in;end close;end endtask
 task move;if(rd||wr)begin open;byte_(rd?8'h17:8'h18);for(j=0;j<512;j=j+1)begin byte_(rd?card[unit[0]][lba[2:0]*512+j]:8'h00);if(wr)card[unit[0]][lba[2:0]*512+j]=in;end close;end endtask
 // ---- Guest.
 integer wrong,i,tries;reg err;
 always @(posedge clk)if(blv&&bld!=={data(1,bl,2*bli+1,gen[1][bl[2:0]]),data(1,bl,2*bli,gen[1][bl[2:0]])})wrong=wrong+1;
 task floppy(input w,input integer at,input [7:0] v);begin
  @(negedge clk);fv=1;fw=w;fa=21'(at);fd=v;#1;while(!fr)begin @(negedge clk);#1;end @(negedge clk);fv=0;frr=1;#1;while(!frv)begin @(negedge clk);#1;end err=fe;got=frd;@(negedge clk);frr=0;end endtask
 task guest(input w,input u,input integer l);begin
  wrong=0;err=0;if(w)now=now+1;
  if(u)begin @(negedge clk);bv=1;bw=w;bl=l;#1;while(!br)begin @(negedge clk);#1;end @(negedge clk);bv=0;brr=1;#1;while(!brv)begin @(negedge clk);#1;end err=be;@(negedge clk);brr=0;end
  else for(i=0;i<512&&!err;i=i+1)begin floppy(w,l*512+i,data(0,l,i,now));if(!err&&!w&&got!==data(0,l,i,gen[0][l]))wrong=wrong+1;end
  if(w&&!err)gen[u][l]=now;
 end endtask
 task fail(input [40*8:1] what);begin bad=bad+1;$display("FAIL case %0d: %0s",cases,what);end endtask
 reg done;integer z;reg w1,u1,w2,u2;integer l1,l2,limits,n,q;
 task one;begin
  cases=cases+1;done=0;
  fork
   begin
    guest(w1,u1,l1);
    if(!err)fail("no error at the limit");
    tries=0;err=1;while(err&&tries<6)begin guest(w2,u2,l2);tries=tries+1;if(!err&&wrong!=0)fail("another sector's data");end
    if(err)fail("second request never served");
    // The guest repeats what gave an error, and all reads back.
    err=1;tries=0;while(err&&tries<6)begin guest(w1,u1,l1);tries=tries+1;end if(err||wrong!=0)fail("first request again");
    guest(0,!u2,4);if(err||wrong!=0)fail("a third sector");
    guest(0,u2,l2);if(err||wrong!=0)fail("second sector read back");
    guest(0,!u1,5);if(err||wrong!=0)fail("a fourth sector");
    guest(0,u1,l1);if(err||wrong!=0)fail("first sector read back");
    guest(0,!u1,6);if(err||wrong!=0)fail("a fifth sector");   // the next case finds neither of its sectors in the buffer
    done=1;
   end
   begin
    // In time up to the request of the case, then late.
    ask;while(!((w1?wr:rd)&&unit=={1'b0,u1}&&lba==l1))begin move;ask;end
    for(n=0;n<limits;n=n+1)begin s.timer=26'h3fffff0;repeat(6000)@(negedge clk);end
    move;while(!done)begin ask;move;end
   end
  join
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)if(card[z][q]!==data(2'(z),q/512,q%512,gen[z][q/512]))begin fail("image");$display("   drive %0d sector %0d",z,q/512);q=q|511;card[z][q]=card[z][q];end
  // The next case starts from right images.
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)card[z][q]=data(2'(z),q/512,q%512,gen[z][q/512]);
 end endtask
 // The image of the first request's drive is changed after the poll that told
 // of it, and its sector moves when the guest already asks the new image.
 reg [7:0] old[0:511];reg go;
 task changed;begin
  cases=cases+1;done=0;go=0;
  fork
   begin
    guest(w1,u1,l1);if(!err)fail("no error at the change");
    wait(go);tries=0;err=1;while(err&&tries<6)begin guest(w2,u1,l2);tries=tries+1;if(!err&&wrong!=0)fail("the old image's data");end
    if(err)fail("new image never served");
    guest(0,!u1,4);if(err||wrong!=0)fail("the other drive");
    guest(0,u1,l2);if(err||wrong!=0)fail("new image read back");
    guest(0,u1,l1);if(err||wrong!=0)fail("new image, first sector");
    guest(0,!u1,6);if(err||wrong!=0)fail("the other drive again");
    done=1;
   end
   begin
    ask;while(!((w1?wr:rd)&&unit=={1'b0,u1}&&lba==l1))begin move;ask;end
    for(q=0;q<512;q=q+1)old[q]=card[u1][l1*512+q];
    now=now+1;for(q=0;q<4096;q=q+1)begin gen[u1][q/512]=now;card[u1][q]=data({1'b0,u1},q/512,q%512,now);end
    mount({7'd0,u1},u1?41820*512:1474560);
    if(u1)begin open;byte_(8'h15);byte_(8'h07);close;open;byte_(8'h15);byte_(8'h06);close;end     // a used fixed disk needs a reset
    #2000 go=1;wait(s.host_read||s.host_write);repeat(50)@(negedge clk);
    // The sector of the request before. Where the microcontroller puts one it
    // takes with 18h is not the core's to say: here it is dropped.
    open;byte_(w1?8'h18:8'h17);for(j=0;j<512;j=j+1)byte_(w1?8'h00:old[j]);close;
    while(!done)begin ask;move;end
   end
  join
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)if(card[z][q]!==data(2'(z),q/512,q%512,gen[z][q/512]))begin fail("image after the change");$display("   drive %0d sector %0d",z,q/512);q=q|511;end
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)card[z][q]=data(2'(z),q/512,q%512,gen[z][q/512]);
 end endtask
 // A transfer of fewer bytes than a sector, with other bytes in them: the
 // sector is asked for again and moves whole. limits: the limit goes by first.
 task short_move(input integer size);begin open;byte_(rd?8'h17:8'h18);for(j=0;j<size;j=j+1)byte_(8'he5);close;end endtask
 task cut(input integer size);begin
  cases=cases+1;done=0;
  fork
   begin
    guest(w1,u1,l1);if(err!=(limits!=0))fail("answer after a short transfer");if(!err&&wrong!=0)fail("data of a short transfer");
    err=1;tries=0;while(err&&tries<6)begin guest(w2,u2,l2);tries=tries+1;end if(err||wrong!=0)fail("the next request");
    err=1;tries=0;while(err&&tries<6)begin guest(w1,u1,l1);tries=tries+1;end if(err||wrong!=0)fail("the same request again");
    guest(0,!u1,4);if(err||wrong!=0)fail("a third sector");
    guest(0,u1,l1);if(err||wrong!=0)fail("read back");
    guest(0,!u1,6);if(err||wrong!=0)fail("a fourth sector");
    done=1;
   end
   begin
    ask;while(!((w1?wr:rd)&&unit=={1'b0,u1}&&lba==l1))begin move;ask;end
    short_move(size);ask;if(!(w1?wr:rd)||unit!={1'b0,u1}||lba!=l1)fail("not asked for again");short_move(size);
    if(limits!=0)begin s.timer=26'h3fffff0;repeat(6000)@(negedge clk);end
    while(!done)begin ask;move;end
   end
  join
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)if(card[z][q]!==data(2'(z),q/512,q%512,gen[z][q/512]))begin fail("image after a short transfer");$display("   drive %0d sector %0d",z,q/512);q=q|511;end
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)card[z][q]=data(2'(z),q/512,q%512,gen[z][q/512]);
 end endtask
 // The guest gives a request up: its controller, or the machine, is reset
 // while the card works. Nobody takes that answer, and what comes next is
 // served. machine: the machine's reset, by the menu. early: the sector comes
 // before the next request, not after. limits: the limit goes by first.
 // last: the write of a sector's last byte, while the whole sector goes out.
 reg machine,early,out;reg last=0;
 task given_up;begin
  cases=cases+1;done=0;go=0;out=0;
  fork
   begin
    if(w1)now=now+1;
    if(u1)begin @(negedge clk);bv=1;bw=w1;bl=l1;#1;while(!br)begin @(negedge clk);#1;end @(negedge clk);bv=0;brr=1;if(w1)gen[1][l1]=now;end   // a whole sector is in the buffer
    else if(last)begin
     for(i=0;i<511;i=i+1)begin floppy(1,l1*512+i,data(0,l1,i,now));if(err)fail("first bytes");end
     @(negedge clk);fv=1;fw=1;fa=21'(l1*512+511);fd=data(0,l1,511,now);gen[0][l1]=now;
    end
    else begin @(negedge clk);fv=1;fw=w1;fa=21'(l1*512+9);fd=8'he5;end
    if(machine)wait(!run);else wait(out);
    @(negedge clk);fv=0;fw=0;brr=0;
    wait(go);tries=0;err=1;while(err&&tries<6)begin guest(w2,u2,l2);tries=tries+1;if(!err&&wrong!=0)fail("another request's data");end
    if(err)fail("next request never served");
    guest(0,!u2,4);if(err||wrong!=0)fail("the other drive");
    guest(0,u1,l1);if(err||wrong!=0)fail("the sector given up");
    guest(0,u2,l2);if(err||wrong!=0)fail("read back");
    guest(0,!u1,6);if(err||wrong!=0)fail("a fifth sector");
    done=1;
   end
   begin
    ask;while(!(((u1&&w1)||last?wr:rd)&&unit=={1'b0,u1}&&lba==l1))begin move;ask;end
    out=1;
    if(machine)begin open;byte_(8'h15);byte_(8'h07);close;#3000;open;byte_(8'h15);byte_(8'h06);close;#1000;end
    if(limits!=0)begin s.timer=26'h3fffff0;repeat(6000)@(negedge clk);end
    if(early)begin move;repeat(3000)@(negedge clk);go=1;end else begin go=1;repeat(3000)@(negedge clk);move;end
    while(!done)begin ask;move;end
   end
  join
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)if(card[z][q]!==data(2'(z),q/512,q%512,gen[z][q/512]))begin fail("image after a request given up");$display("   drive %0d sector %0d",z,q/512);q=q|511;end
  for(z=0;z<2;z=z+1)for(q=0;q<8*512;q=q+1)card[z][q]=data(2'(z),q/512,q%512,gen[z][q/512]);
 end endtask
 initial begin
  for(z=0;z<2;z=z+1)for(q=0;q<4096;q=q+1)begin gen[z][q/512]=0;card[z][q]=data(2'(z),q/512,q%512,0);end
  repeat(9)@(negedge clk);reset=0;force s.bios_ready=1'b1;#1000;mount(0,1474560);mount(1,41820*512);
  open;byte_(8'h15);byte_(8'h06);close;#2000;if(!fp||!dp||!run)fail("start");
  if(!$value$plusargs("part=%d",part))part=-1;     // +part=0..15: some of the cases
  for(limits=1;limits<3;limits=limits+1)for(m=0;m<16;m=m+1)if(part<0||part=={limits[1],m[2]})begin
   {w1,u1,w2}=m[2:0];u2=m[3]?u1:!u1;l1=1;l2=m[3]?2:1;
   one;$display("%0d limits, %0s of %0s, then %0s of %0s: %0d errors so far",limits,w1?"write":"read",u1?"C:":"A:",w2?"write":"read",m[3]?"another sector":"the other drive",bad);
  end
  for(m=0;m<16;m=m+1)if(part<0||part=={1'b1,m[1:0]})begin
   {w2,u1,w1}=m[2:0];l1=1;l2=m[3]?2:1;
   changed;$display("%0s of %0s, image changed, then %0s of %0s: %0d errors so far",w1?"write":"read",u1?"C:":"A:",w2?"write":"read",m[3]?"another sector":"the same sector",bad);
  end
  for(limits=0;limits<2;limits=limits+1)for(n=0;n<4;n=n+1)for(m=0;m<4;m=m+1)if(part<0||part==8+{limits[0],m[1]})begin
   {u1,w1}=m[1:0];w2=n[0];u2=n[1]?u1:!u1;l1=1;l2=n[1]?2:1;
   cut(n==0?0:n==1?1:n==2?256:511);$display("%0s of %0s cut short%0s: %0d errors so far",w1?"write":"read",u1?"C:":"A:",limits?", then the limit":"",bad);
  end
  for(n=0;n<8;n=n+1)for(m=0;m<16;m=m+1)if((n[0]||!m[0])&&(part<0||part==12+n[2:1]))begin   // the fixed disk's request ends only with the machine
   {limits,early,machine}={29'd0,n[2:0]};{w2,u2,w1,u1}=m[3:0];l1=1;l2=2;
   given_up;$display("%0s of %0s given up%0s%0s, sector %0s the next request, a %0s of %0s: %0d errors so far",w1?"write":"read",u1?"C:":"A:",machine?" by a reset of the machine":"",limits?", the limit gone by":"",early?"before":"after",w2?"write":"read",u2?"C:":"A:",bad);
  end
  for(n=0;n<8;n=n+1)for(m=0;m<8;m=m+1)if(part<0||part==12+n[2:1])begin
   {limits,early,machine}={29'd0,n[2:0]};{l2,w2,u2}={31'd0,m[2:0]};l2=l2+1;u1=0;w1=1;last=1;
   given_up;$display("last byte of a sector of A: given up%0s%0s, sector %0s the next request, a %0s of %0s: %0d errors so far",machine?" by a reset of the machine":"",limits?", the limit gone by":"",early?"before":"after",w2?"write":"read",u2?"C:":"A:",bad);last=0;
  end
  $display("%0s, %0d cases, %0d errors",bad?"FAIL":"PASS",cases,bad);$finish;end
 initial begin #2000000000 $display("FAIL hang, case %0d state %0d hr %b hw %b",cases,s.state,s.host_read,s.host_write);$finish;end
endmodule
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);assign outclk=inclk[0];endmodule
