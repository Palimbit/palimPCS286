// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Images changed, taken out or protected
// while the guest writes: the floppy controller (pcs286_wd37c65_floppy) and a
// fixed disk client on the MiSTer image service, against a model of the host.
// The host is one thread: it either serves one whole sector or changes an
// image, and it tells the core of a change after the file has been changed.
// With SIDI defined: the storage module of the SiDi, the floppy program of
// pcs286_slow_devices and the microcontroller on the SPI port instead.
// One case for each run: +unit=0|2, +event=<n>, +phase=<n>, +read; in the last
// two phases the change comes +gap=<n> host clocks after a whole sector. On the
// SiDi, +gap moves the change of the phase "leaving" along the byte time.
`timescale 1ns/1ps
// Event 4 is a chain: single commands one after the other, as a file copy, with
// the change between two of them (phase 0) or in the middle of one (phase 1), and
// the repeats of the BIOS and DOS until they give up. Phase 2: the disk changes with
// the motor off, while the guest reads the fixed disk, and nobody looks at the drive
// until the new one is in. The change line has to wait for a step.
// Event 5 (MiSTer) is a reset of the machine: with the same images (phase 0) the
// drive is not empty at any moment; with the floppy changed during the reset
// (phase 1) it is a change as any other.
// Event 6 (MiSTer): the host serves nothing for a while, as when an image is taken
// out with its menu, and the other unit asks for a sector behind. SHORT is one
// second where the limit of the service is 1.8 s, LONG goes past it. Phase 0:
// SHORT, then the image is taken out. 1: LONG, the host had read the request
// before and serves it late. 2: LONG, then the image is taken out. 3: SHORT.
// Event 7 (MiSTer): the change of the fixed disk restarts the machine, by
// pcs286_mister_disk_restart and the reset registers of the board. +change=0 takes
// the image out, 1 puts another one, 2 the same one, 3 one of a size that is no
// disk. Phases 0 to 5 as above; 6: the guest uses no drive; 7: it writes the floppy.
// Event 8 (MiSTer): what must not restart it, and images mounted during a reset.
module image_change_tb #(parameter integer SWAP_EMPTY_CLOCKS=0);
 localparam integer EJECT=0,SWAP=1,PROTECT=2,OTHER=3,CHAIN=4,RESET=5,PAUSE=6,RESTART=7,STAY=8,TRIES=5;
 localparam integer HOST_LIMIT=400000,SHORT=222222,LONG=600000;
 localparam integer WAITING=0,BETWEEN=1,LEAVING=2,MIDDLE=3,WRITTEN=4,VERIFIED=5;
 localparam [63:0] FLOPPY=1474560,FIXED=42864640;
 reg clk=0;always #10 clk=~clk;
`ifdef SIDI
 localparam integer TICK=12;
`endif
 reg service_clk=0;always #17.777778 service_clk=~service_clk;
 reg reset_n=0,client_up=0,allow_writes=1,protect_a=0,img_readonly=0;
 reg [2:0] img_mounted=0,sd_ack=0;reg [63:0] img_size=0;
 wire [2:0] sd_rd,sd_wr;wire [31:0] sd_lba;wire [7:0] sd_buff_din;
 reg sd_buff_wr=0;reg [13:0] sd_buff_addr=0;reg [7:0] sd_buff_dout=0;
 wire fault,service_pending,media_present,media_720,media_ready,media_rsp_valid,media_error,media_writable;
 wire [7:0] media_rdata,media_wdata;wire media_valid,media_rsp_ready,media_write;wire [20:0] media_address;
 wire hdd_present,hdd_40,hdd_writable,block_ready,block_load_valid,block_rsp_valid,block_error;
 reg block_valid=0,block_write=0,block_rsp_ready=0;reg [31:0] block_lba=0;
 wire [7:0] block_read_index,block_load_index;wire [15:0] block_load_data;reg [15:0] block_read_data=0;
`ifdef SIDI
 reg sck=1,mosi=0,ss_data_n=1,ss_osd_n=1,ss_user_n=1;wire miso,run;wire disk_writable_image;wire writable=disk_writable_image;
 assign service_pending=storage.state!=0||storage.host_read||storage.host_write||storage.dirty;assign {sd_rd,sd_wr}={storage.host_read?3'b001<<{storage.unit[0],1'b0}:3'b0,storage.host_write?3'b001<<{storage.unit[0],1'b0}:3'b0};
 assign sd_lba={15'b0,storage.lba};assign hdd_writable=1;
 reg [6:0] slow=0;always @(posedge clk)slow<=slow+1;
 pcs286_sidi_storage #(.SLOW_ENGINE(2),.SWAP_EMPTY_TICKS(SWAP_EMPTY_CLOCKS/128)) storage(.clk(clk),.reset(!reset_n),.slow_tick(&slow),.sck(sck),.mosi(mosi),.ss_data_n(ss_data_n),.ss_osd_n(ss_osd_n),.ss_user_n(ss_user_n),.miso(miso),
  .run(run),.failed(fault),.load_ready(1'b1),.key_ready(1'b1),
  .floppy_present(media_present),.floppy_720(media_720),.floppy_writable(media_writable),.floppy_valid(media_valid),.floppy_write(media_write),.floppy_ready(media_ready),
  .floppy_address(media_address),.floppy_wdata(media_wdata),.floppy_rsp_valid(media_rsp_valid),.floppy_rsp_ready(media_rsp_ready),.floppy_rdata(media_rdata),.floppy_error(media_error),
  .disk_present(hdd_present),.disk_40(hdd_40),.disk_writable(disk_writable_image),.block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),.block_load_index(block_load_index),.block_load_data(block_load_data),
  .block_rsp_valid(block_rsp_valid),.block_rsp_ready(block_rsp_ready),.block_error(block_error),
  .battery_busy(1'b0),.battery_changed(1'b0),.battery_index(6'd0),.battery_q(8'd0),.cd_hold(1'b0),.cd_reply(8'd0));
 reg access=0,writing=0;reg [2:0] address=0;reg [7:0] wdata=0;wire idle,done,irq,dreq;wire [7:0] rdata;
 reg dack_valid=0,dack_end=0,dack_tc=0;reg [1:0] dack_type=0;reg [7:0] dack_wdata=0;wire dack_done;wire [7:0] dack_rdata;
 wire alive=1;
 reg [4:0] ticks=0;always @(posedge clk)ticks<=ticks==TICK-1?0:ticks+1;
 pcs286_slow_devices #(.FDC_ENABLE(1),.TIMER_TICKS(16)) floppy(.clk(clk),.reset(!run),.service_tick(ticks==0),
  .access(access),.writing(writing),.debug(1'b0),.floppy(1'b1),.address({1'b0,address}),.wdata(wdata),.idle(idle),.done(done),.rdata(rdata),
  .input_valid(1'b0),.input_kind(2'd0),.input_data(8'd0),.irq6(irq),.dreq(dreq),
  .dack_valid(dack_valid),.dack_type(dack_type),.dack_wdata(dack_wdata),.dack_done(dack_done),.dack_rdata(dack_rdata),.dack_end(dack_end),.dack_tc(dack_tc),
  .media_present(media_present),.media_720(media_720),.media_writable(media_writable),.media_valid(media_valid),.media_ready(media_ready),.media_address(media_address),
  .media_write(media_write),.media_wdata(media_wdata),.media_rsp_valid(media_rsp_valid),.media_rsp_ready(media_rsp_ready),.media_rdata(media_rdata),.media_error(media_error));
`else
 wire writable=1;
 // The reset registers of the board: reset_sync of pcs286.sv, then cpu_start of the
 // machine. Only the events of the restart connect the output of the module.
 wire disk_restart;reg follow=0;reg [1:0] reset_sync=0;reg [2:0] cpu_start=7;integer restarts=0;
 pcs286_mister_disk_restart restarter(.clk(service_clk),.mounted(img_mounted[2]),.image_size(img_size),.restart(disk_restart));
 always @(posedge clk)reset_sync<={reset_sync[0],follow&&disk_restart};
 always @(posedge clk or posedge reset_sync[1])if(reset_sync[1])cpu_start<=0;else cpu_start<={cpu_start[1:0],1'b1};
 wire machine_up=client_up&&cpu_start[2];wire alive=machine_up;
 always @(negedge cpu_start[2])restarts=restarts+1;
 pcs286_mister_media #(.TIMEOUT_CYCLES(HOST_LIMIT),.SWAP_EMPTY_CLOCKS(SWAP_EMPTY_CLOCKS)) service(
  .nv_mount_valid(),.nv_mount_present(),.nv_mount_writable(),.nv_mount_epoch(),
  .nv_req_valid(1'b0),.nv_req_write(1'b0),.nv_req_slot(1'b0),.nv_req_epoch(32'b0),.nv_req_ready(),
  .nv_write_valid(1'b0),.nv_write_index(9'b0),.nv_write_data(8'b0),.nv_write_ready(),
  .nv_rsp_valid(),.nv_rsp_error(),.nv_rsp_ready(1'b1),.nv_read_addr(9'b0),.nv_read_data(),.client_up(machine_up),.*);
 // The controller counts a slow clock, so that a sector lasts 32768 clocks.
 reg access=0,writing=0;reg [2:0] address=0;reg [7:0] wdata=0;wire idle,done,irq,dreq,transfer;wire [7:0] rdata;
 reg dack_valid=0,dack_end=0,dack_tc=0;reg [1:0] dack_type=0;reg [7:0] dack_wdata=0;wire dack_done;wire [7:0] dack_rdata;
 pcs286_wd37c65_floppy #(.CLOCK_HZ(4_000_000),.MEDIA_TIMEOUT_CLOCKS(8_000_000)) floppy(
  .reset(!machine_up),.media_writable(media_writable&&!protect_a),.drive_motor(),.drive_step(),.*);
`endif
 // ---- Images: two for each unit, 32 sectors of each kept.
 localparam integer HELD=32;
 reg [7:0] store[0:2*3*HELD*512-1];integer generation[0:2];
 function integer place(input integer g,u,l,o);place=((g*3+u)*HELD+l%HELD)*512+o;endfunction
 function [7:0] original(input integer g,u);original=8'(8'h11+g*8'h40+u);endfunction
 function integer count_of(input integer g,u,l,input [7:0] v);integer z;begin
  count_of=0;for(z=0;z<512;z=z+1)if(store[place(g,u,l,z)]===v)count_of=count_of+1;end endfunction
 // ---- Host.
 reg [63:0] size_override=0;reg same_image=0;
 reg machine_off=0;
 reg stop=0;reg parked=0;integer served=0;integer hk,hu,hg;reg hw;reg [31:0] hl;
 reg order=0,ordered=0;integer gap=-1;integer order_unit=0;reg order_present=0;
 reg gone[0:2];
 integer pause=0,pause_phase=0,pause_unit=0;reg silent=0,behind=0;
`ifdef SIDI
 // The microcontroller: a poll, a sector or a change in each turn.
 reg [7:0] in,sent=8'hff;wire [7:0] options={5'b0,allow_writes,!protect_a,machine_off};integer hb,hj;
 task spi(input [7:0] o);begin for(hb=7;hb>=0;hb=hb-1)begin sck=0;mosi=o[hb];#60;in[hb]=miso;sck=1;#60;end end endtask
 task close;begin #100;ss_user_n=1;ss_data_n=1;#600;end endtask
 task user(input [7:0] c);begin #100;ss_user_n=0;#100;spi(c);end endtask
 task data2(input [7:0] c,input [7:0] v);begin #100;ss_data_n=0;#100;spi(c);spi(v);close;end endtask
 task announce(input integer u,input reg present);reg [31:0] size;begin
  generation[u]=1;size=present?(u==0?FLOPPY:FIXED):0;
  user(8'h1d);for(hj=0;hj<8;hj=hj+1)spi(hj<4?size[8*hj+:8]:8'h00);close;user(8'h1c);spi(u==0?8'd0:8'd1);close;end endtask
 initial begin wait(reset_n);#1000;data2(8'h55,8'h00);data2(8'h53,8'hff);data2(8'h53,8'h00);forever begin
  @(negedge clk);
  if(sent!==options)begin sent=options;user(8'h15);spi(sent);close;end
  if(order&&!ordered)begin announce(order_unit,order_present);if(!order_present)gone[order_unit]=1;ordered=1;end
  else if(stop)parked=1;
  else begin parked=0;
   user(8'h16);spi(0);hw=in[1];hk=in[0];spi(0);hu=in[1:0]==0?0:2;for(hj=3;hj>=0;hj=hj-1)begin spi(0);hl[8*hj+:8]=in;end close;
   if(hw||hk!=0)begin hg=generation[hu];user(hk!=0?8'h17:8'h18);
    for(hk=0;hk<512;hk=hk+1)begin spi(hw?8'h00:gone[hu]?8'h00:store[place(hg,hu,hl,hk)]);if(hw&&!gone[hu])store[place(hg,hu,hl,hk)]=in;end
    close;served=served+1;end
  end
 end end
`else
 task announce(input integer u,input reg present);begin
  // The file first, then the size and the notice.
  generation[u]=same_image?0:1;if(gap<0)repeat(60)@(negedge service_clk);
  img_size=!present?0:size_override!=0?size_override:u==0?FLOPPY:u==1?1024:FIXED;img_mounted=3'b001<<u;repeat(12)@(negedge service_clk);img_mounted=0;repeat(60)@(negedge service_clk);
 end endtask
 initial forever begin
  @(negedge service_clk);
  if(order&&!ordered)begin announce(order_unit,order_present);if(!order_present)gone[order_unit]=1;ordered=1;end
  else if(stop)parked=1;
  else if(pause!=0&&pause_phase!=1&&((|sd_rd)||(|sd_wr)))begin
   silent=1;repeat(pause)@(negedge service_clk);silent=0;pause=0;if(pause_phase!=3)begin announce(pause_unit,0);gone[pause_unit]=1;end
  end
  else begin parked=0;if((|sd_rd)||(|sd_wr))begin
   hu=(sd_rd[0]||sd_wr[0])?0:(sd_rd[1]||sd_wr[1])?1:2;hw=|sd_wr;hl=sd_lba;hg=generation[hu];
   if(pause!=0)begin silent=1;repeat(pause)@(negedge service_clk);silent=0;pause=0;end
   repeat(30)@(negedge service_clk);sd_ack=3'b001<<hu;sd_buff_addr=0;repeat(3)@(negedge service_clk);
   for(hk=0;hk<512;hk=hk+1)begin
    sd_buff_addr=14'(hk);
    if(hw)begin repeat(2)@(negedge service_clk);if(!gone[hu])store[place(hg,hu,hl,hk)]=sd_buff_din;end
    else begin sd_buff_dout=gone[hu]?8'h00:store[place(hg,hu,hl,hk)];sd_buff_wr=1;@(negedge service_clk);end
   end
   if(hw)begin sd_buff_addr=512;repeat(2)@(negedge service_clk);end
   sd_buff_wr=0;repeat(2)@(negedge service_clk);sd_ack=0;served=served+1;repeat(gap<0?20:gap)@(negedge service_clk);
  end end
 end
`endif
 // ---- The event, once.
 integer unit,event_number,phase;reg reading,happened=0;integer wrong=0;
 task bad(input string what);begin wrong=wrong+1;$display("  WRONG: %s",what);end endtask
 // The options reach the core.
 task settle;begin
`ifdef SIDI
  wait(sent===options);repeat(100)@(posedge clk);wait(ss_user_n);
`endif
  repeat(200)@(posedge clk);end endtask
 task act;begin happened=1;case(event_number)
  EJECT,SWAP:begin order_unit=unit;order_present=event_number==SWAP;order=1;wait(ordered);end
  PROTECT:begin if(unit==0)protect_a=1;else allow_writes=0;settle();end
  default:begin order_unit=unit==0?2:0;order_present=1;order=1;wait(ordered);end
 endcase repeat(200)@(posedge clk);end endtask
 // ---- Floppy: registers and DMA.
 reg [7:0] rd;reg [7:0] result[0:15];integer results;
 task io(input w,input [2:0] a,input [7:0] d);begin
  @(negedge clk);while(!idle)@(negedge clk);access=1;writing=w;address=a;wdata=d;@(negedge clk);access=0;while(!done)@(negedge clk);rd=rdata;end endtask
 task out5(input [7:0] d);begin do io(0,4,0);while((rd&8'hc0)!=8'h80);io(1,5,d);end endtask
 task get_results;begin results=0;do begin io(0,4,0);if((rd&8'hc0)==8'hc0)begin io(0,5,0);result[results]=rd;results=results+1;rd=8'h10;end end while(rd[4]);end endtask
 task seek(input [7:0] cylinder);begin out5(8'h0f);out5(0);out5(cylinder);while(!irq)@(posedge clk);out5(8'h08);get_results();end endtask
 // The sector being moved, the byte in it, and the value written.
 integer bytes=0,limit=0,data_errors=0;reg dma_on=0,to_disk=0;reg [7:0] value=0,expected=0,format_first=0;reg formatting=0;
 always begin
  @(negedge clk);
  if(dma_on&&dreq)begin
   dack_type=to_disk?2'b10:2'b01;
   dack_wdata=!formatting?value:bytes%4==0?8'd0:bytes%4==1?8'd0:bytes%4==2?8'(bytes/4+1):8'd2;
   dack_valid=1;while(!dack_done&&alive)@(negedge clk);dack_valid=0;
   if(!to_disk&&dack_rdata!==expected)data_errors=data_errors+1;
   bytes=bytes+1;@(negedge clk);dack_end=1;dack_tc=bytes==limit;@(negedge clk);dack_end=0;dack_tc=0;
  end
 end
 // READ or WRITE DATA of n sectors from LBA l on cylinder 0; ok: no error.
 task transfer_floppy(input integer l,n,input reg w,output reg ok);integer h,s;begin
  h=l/18;s=l%18+1;bytes=0;limit=n*512;to_disk=w;data_errors=0;formatting=0;dma_on=1;
  out5(w?8'hc5:8'he6);out5(8'(h*4));out5(0);out5(8'(h));out5(8'(s));out5(2);out5(18);out5(8'h1b);out5(8'hff);
  while(!irq)@(posedge clk);dma_on=0;get_results();
  ok=results==7&&result[0][7:6]==0&&bytes==limit;if(!w&&ok&&data_errors!=0)bad("the floppy read gives other data");end endtask
 task format_track(input [7:0] fill,output reg ok);begin
  bytes=0;limit=18*4;to_disk=1;formatting=1;dma_on=1;
  out5(8'h4d);out5(0);out5(2);out5(18);out5(8'h54);out5(fill);
  while(!irq)@(posedge clk);dma_on=0;formatting=0;get_results();ok=results==7&&result[0][7:6]==0;end endtask
 // ---- Fixed disk: sectors one after the other, as the ATA block asks them.
 integer loads=0,load_errors=0;
 always @(posedge clk)begin block_read_data<={value,value};
  if(block_load_valid)begin loads<=loads+1;if(block_load_data!=={expected,expected})load_errors<=load_errors+1;end end
 task transfer_fixed(input integer l,n,input reg w,output reg ok);integer j;begin
  ok=1;for(j=0;j<n&&ok;j=j+1)if(w&&!writable)ok=0;else begin
   loads=0;load_errors=0;@(negedge clk);block_lba=l+j;block_write=w;block_valid=1;do @(posedge clk);while(!block_ready);@(negedge clk);block_valid=0;
   while(!block_rsp_valid)@(posedge clk);@(negedge clk);ok=!block_error;
   if(ok&&!w&&(loads!=256||load_errors!=0))bad("the fixed disk read gives other data");
   block_rsp_ready=1;@(negedge clk);block_rsp_ready=0;if(!behind)bytes=(j+1)*512;repeat(25)@(posedge clk);
  end end endtask
 task transfer_unit(input integer u,l,n,input reg w,input [7:0] v,output reg ok);begin
  value=v;expected=v;if(u==0)transfer_floppy(l,n,w,ok);else transfer_fixed(l,n,w,ok);end endtask
 // One sector as the BIOS writes it: a change of disk is an error, and after an
 // error the heads go back to cylinder 0.
 task bios_write(input integer l,output reg ok);begin
  io(0,7,0);ok=!rd[7];if(ok)transfer_floppy(l,1,1,ok);
  if(!ok)begin out5(8'h07);out5(0);while(!irq)@(posedge clk);out5(8'h08);get_results();seek(1);seek(0);end end endtask
 // The change line, as often as it is read.
 task line(input reg up,input string what);integer z;begin
  for(z=0;z<3;z=z+1)begin io(0,7,0);if(rd[7]!==up)bad(what);end end endtask
 task unseen_change;integer z;reg good;begin
  bios_write(4,good);if(!good)bad("the first disk takes no write");
  io(1,2,8'h0c);
  order_unit=0;order_present=1;order=1;wait(ordered);repeat(300)@(posedge clk);
  if(media_present)bad("the drive is not empty after the change");
  while(!media_present)@(posedge clk);
  transfer_unit(2,1,8,0,original(0,2),good);if(!good)bad("the fixed disk does not read meanwhile");
  io(1,2,8'h1c);line(1,"nobody looked, and the change line is down");
  bytes=0;bios_write(4,good);if(good)bad("the write goes on without an error");if(bytes!=0)bad("the refused write moves data");
  // The BIOS has moved the heads after the error.
  line(0,"the change line stays after a step");
  repeat(3000)@(posedge clk);for(z=0;z<HELD;z=z+1)if(count_of(1,0,z,original(1,0))!=512)bad($sformatf("sector %0d of the new disk is changed",z));
  transfer_unit(0,5,1,1,8'hee,good);if(!good||count_of(1,0,5,8'hee)!=512)bad("the new disk takes no write");
  $display("%s unseen change wrong %0d",wrong==0?"PASS":"FAIL",wrong);$finish;end endtask
 task chain;integer n,t,z,changed_sectors;reg good,given_up;time from;begin
  value=8'hbb;given_up=0;
  for(n=0;n<12&&!given_up;n=n+1)begin
   if(n==4&&phase==0)begin unit=0;order_unit=0;order_present=1;order=1;wait(ordered);repeat(300)@(posedge clk);end
   from=$time;good=0;
   fork
    for(t=0;t<TRIES&&!good;t=t+1)bios_write(4+n,good);
    if(n==4&&phase!=0)begin bytes=0;wait(bytes==256);unit=0;order_unit=0;order_present=1;order=1;wait(ordered);end
   join
   given_up=!good;
  end
  if(given_up)$display("  given up at sector %0d after %0d clocks of repeats",n-1,($time-from)/20);
  repeat(3000)@(posedge clk);changed_sectors=0;for(z=0;z<HELD;z=z+1)if(count_of(1,0,z,original(1,0))!=512)changed_sectors=changed_sectors+1;
  if(changed_sectors!=0)bad($sformatf("the copy goes on on the new disk: %0d sectors",changed_sectors));
  while(!media_present)@(posedge clk);bios_write(20,good);bios_write(20,good);if(!good)bad("the new disk takes no write once it is in");
  $display("%s chain phase %0d wrong %0d",wrong==0?"PASS":"FAIL",phase,wrong);$finish;end endtask
`ifndef SIDI
 task reset_case;integer z,gaps,n;reg good;begin
  gaps=0;n=0;
  @(negedge clk);client_up=0;repeat(200)@(posedge clk);
  if(phase==1)begin gap=-1;order_unit=0;order_present=1;order=1;wait(ordered);repeat(200)@(posedge clk);end
  @(negedge clk);client_up=1;
  for(z=0;z<SWAP_EMPTY_CLOCKS+2000;z=z+1)begin @(posedge clk);#1;if(!media_present)gaps=gaps+1;end
  if(phase==0&&gaps!=0)bad($sformatf("the drive is empty for %0d clocks after a reset with the same disk",gaps));
  if(phase==1&&(gaps<SWAP_EMPTY_CLOCKS||gaps>SWAP_EMPTY_CLOCKS+10))bad($sformatf("the drive is empty for %0d clocks after a change during the reset",gaps));
  if(!media_present)bad("the drive stays empty");
  io(1,2,8'h08);io(1,2,8'h1c);io(1,7,0);while(!irq)@(posedge clk);for(z=0;z<4;z=z+1)begin out5(8'h08);get_results();end
  out5(8'h03);out5(8'hdf);out5(8'h02);
  io(0,7,0);if(!rd[7])bad("the change line is down after the reset");
  seek(1);seek(0);
  transfer_unit(0,3,1,0,original(phase,0),good);if(!good)bad("the floppy does not read after the reset");
  transfer_unit(0,4,1,1,8'hbb,good);if(!good||count_of(phase,0,4,8'hbb)!=512)bad("the floppy does not write after the reset");
  if(count_of(1-phase,0,4,original(1-phase,0))!=512)bad("the other image is changed");
  $display("%s reset phase %0d wrong %0d",wrong==0?"PASS":"FAIL",phase,wrong);$finish;end endtask
`endif
 // ---- The case.
 reg ok;integer k,g,other,left,change;wire asked=reading?sd_rd[unit]:sd_wr[unit];
`ifndef SIDI
 wire leaving=service.images.worker.state==1||service.images.worker.state==2;
 // The floppy controller after a reset, as the BIOS starts it.
 task floppy_start;integer z;begin
  io(1,2,8'h08);io(1,2,8'h1c);io(1,7,0);while(!irq)@(posedge clk);for(z=0;z<4;z=z+1)begin out5(8'h08);get_results();end
  out5(8'h03);out5(8'hdf);out5(8'h02);seek(1);seek(0);end endtask
 task change_disk;begin
  order_unit=2;order_present=change!=EJECT;same_image=change==2;size_override=change==3?1474560:0;
  order=1;wait(ordered);if(!order_present)gone[2]=1;end endtask
 task restart_case;reg good,wrote;integer z,old_sectors,seen;begin
  follow=1;wrote=!reading;bytes=0;seen=restarts;
  // The guest goes on until the reset stops it.
  fork begin:guest
   if(phase==7)forever transfer_unit(0,4,4,wrote,wrote?8'hbb:original(0,0),good);
   else if(phase!=6)forever transfer_unit(2,4,4,wrote,wrote?8'hbb:original(0,2),good);
  end join_none
  if(phase<6)begin wait(bytes>=512);repeat(2)@(posedge clk);end
  case(phase)
   WAITING:begin wait(sd_ack==0);stop=1;wait(parked);wait(asked);repeat(100)@(posedge clk);end
   BETWEEN:wait(!service_pending&&!(|sd_wr)&&!(|sd_rd)&&sd_ack==0);
   LEAVING:wait(leaving);
   WRITTEN:wait(sd_ack[2]&&hw);
   VERIFIED:wait(sd_ack[2]&&!hw);
   MIDDLE:wait(sd_ack[2]);
   7:wait(sd_ack[0]);
   default:begin end
  endcase
  change_disk();stop=0;
  for(z=0;z<20000&&machine_up;z=z+1)@(posedge clk);
  if(machine_up)bad("the machine does not restart");
  disable guest;
  @(negedge clk);block_valid=0;block_rsp_ready=0;access=0;dma_on=0;dack_valid=0;dack_end=0;dack_tc=0;formatting=0;
  wait(machine_up);repeat(8000)@(posedge clk);
  if(restarts!=seen+1)bad($sformatf("%0d starts for one change",restarts-seen));
  if(!machine_up)bad("the machine stays in reset");
  if(fault&&change!=3)bad("the image service has stopped");
  // Nothing of the old machine reaches the new image, and no sector is split.
  for(z=0;z<HELD;z=z+1)begin
   if(change!=2&&count_of(1,2,z,original(1,2))!=512)bad($sformatf("sector %0d of the new image is changed",z));
   if(count_of(0,2,z,original(0,2))!=512&&count_of(0,2,z,8'hbb)!=512)bad($sformatf("sector %0d of the old image is split",z));
   if(count_of(0,0,z,original(0,0))!=512&&count_of(0,0,z,8'hbb)!=512)bad($sformatf("sector %0d of the floppy is split",z));
  end
  old_sectors=0;for(z=0;z<HELD;z=z+1)if(count_of(0,2,z,8'hbb)==512)old_sectors=old_sectors+1;
  if(wrote&&phase==WRITTEN&&old_sectors==0)bad("the sector the host had taken is lost");
  if(!media_present)bad("the floppy has left its drive");
  floppy_start();
  g=change==2?0:1;
  if(change==SWAP||change==2)begin
   if(!hdd_present)bad("the new image is not there after the restart");
   transfer_unit(2,20,1,0,original(g,2),good);if(!good)bad("the new image does not read after the restart");
   transfer_unit(2,20,1,1,8'hee,good);if(!good||count_of(g,2,20,8'hee)!=512)bad("the new image takes no write after the restart");
  end else begin
   if(hdd_present)bad("the disk is still there after the restart");
   transfer_unit(2,20,1,0,original(1,2),good);if(good)bad("the empty drive reads");
  end
  transfer_unit(0,21,1,0,original(0,0),good);if(!good)bad("the floppy does not read after the restart");
  transfer_unit(0,21,1,1,8'hcc,good);if(!good||count_of(0,0,21,8'hcc)!=512)bad("the floppy does not write after the restart");
  repeat(8000)@(posedge clk);if(restarts!=seen+1)bad("the machine restarts again");
  $display("%s restart change %0d phase %0d read %0d wrong %0d",wrong==0?"PASS":"FAIL",change,phase,reading,wrong);$finish;end endtask
 task quiet_change(input integer u,input reg present,input [63:0] bytes_of,input integer starts,input string what);integer seen;begin
  seen=restarts;size_override=bytes_of;same_image=1;ordered=0;order_unit=u;order_present=present;order=1;wait(ordered);order=0;ordered=0;
  repeat(12000)@(posedge clk);if(restarts!=seen+starts)bad($sformatf("%s: %0d starts",what,restarts-seen));end endtask
 task stay_case;integer from;begin
  follow=1;
  quiet_change(0,1,0,0,"another floppy");quiet_change(0,0,0,0,"the floppy taken out");quiet_change(0,1,737280,0,"a floppy put in");
  quiet_change(1,1,0,0,"the file of the CMOS");quiet_change(1,0,0,0,"the file of the CMOS taken out");
  quiet_change(2,1,0,1,"the same fixed disk");quiet_change(2,0,0,1,"the fixed disk taken out");
  quiet_change(2,0,0,0,"the empty drive emptied again");quiet_change(2,1,1474560,0,"a size that is no disk in the empty drive");
  quiet_change(2,1,21411840,1,"a disk of 20 MB in the empty drive");quiet_change(2,1,42864640,1,"a disk of 40 MB for it");
  quiet_change(2,1,1474560,1,"a size that is no disk for it");
  // Start-up: the host holds the reset and mounts the saved images.
  @(negedge clk);client_up=0;repeat(200)@(posedge clk);
  quiet_change(2,1,0,1,"a saved image");
  @(negedge clk);client_up=1;from=restarts;#1;if(!machine_up)bad("the restart outlasts the reset of the host");
  repeat(12000)@(posedge clk);if(restarts!=from)bad("a second start after the saved image");
  if(!hdd_present)bad("the saved image is not there");
  $display("%s changes that restart nothing wrong %0d",wrong==0?"PASS":"FAIL",wrong);$finish;end endtask
 task pause_case;reg good,good_behind,in_time;integer z;begin
  // The unit and the one behind go in opposite directions.
  value=reading?8'hcc:8'hbb;expected=reading?original(0,unit):original(0,other);
  pause_phase=phase;pause_unit=unit;pause=phase==1||phase==2?LONG:SHORT;behind=1;in_time=0;
  fork
   begin if(unit==0)transfer_floppy(4,1,!reading,good);else transfer_fixed(4,1,!reading,good);in_time=silent;end
   begin wait(asked);repeat(50)@(posedge clk);if(other==0)transfer_floppy(9,1,reading,good_behind);else transfer_fixed(9,1,reading,good_behind);end
  join
  behind=0;repeat(3000)@(posedge clk);
  if(good!=(phase==3))bad(good?"the transfer gives no error":"the pause gives an error");
  if((phase==1||phase==2)&&!in_time)bad("the error waits for the host");
  if(!good_behind)bad("the request behind gives an error");
  if(reading&&count_of(0,other,9,8'hcc)!=512)bad("the sector behind is not written");
  if(!reading)begin z=count_of(0,unit,4,8'hbb);
   if(phase==3?z!=512:z!=512&&count_of(0,unit,4,original(0,unit))!=512)bad("the sector is missing or split");
   if((phase==0||phase==2)&&z!=0)bad("a sector of the image taken out is changed");end
  for(z=0;z<HELD;z=z+1)begin
   if(z!=4&&count_of(0,unit,z,original(0,unit))!=512)bad("another sector of the unit is changed");
   if(z!=9&&count_of(0,other,z,original(0,other))!=512)bad("another sector of the other unit is changed");end
  if(fault)bad("the image service has stopped");
  if(phase==0||phase==2)begin transfer_unit(unit,5,1,0,original(0,unit),good);if(good)bad("the empty drive reads");end
  else begin transfer_unit(unit,5,1,0,original(0,unit),good);if(!good)bad("the drive does not read after the pause");
   transfer_unit(unit,6,1,1,8'hdd,good);if(!good||count_of(0,unit,6,8'hdd)!=512)bad("the drive does not write after the pause");end
  transfer_unit(other,10,1,1,8'hee,good);if(!good||count_of(0,other,10,8'hee)!=512)bad("the other drive does not write after the pause");
  $display("%s pause phase %0d wrong %0d",wrong==0?"PASS":"FAIL",phase,wrong);$finish;end endtask
`endif
 
`ifdef SIDI
 // The sector is on its way into the buffer: a part of it for the floppy.
 wire leaving=unit==0?storage.dirty&&storage.state==0&&bytes%512>200:storage.state==3;
 task machine_reset;begin machine_off=1;settle();machine_off=0;settle();wait(run);repeat(3000)@(posedge clk);end endtask
`else
 task machine_reset;begin client_up=0;repeat(200)@(posedge clk);client_up=1;repeat(600)@(posedge clk);end endtask
`endif

 initial begin
  if(!$value$plusargs("unit=%d",unit))unit=0;if(!$value$plusargs("event=%d",event_number))event_number=SWAP;
  if(!$value$plusargs("gap=%d",gap))gap=-1;
  if(!$value$plusargs("change=%d",change))change=SWAP;
  if(!$value$plusargs("phase=%d",phase))phase=WAITING;reading=$test$plusargs("read");other=unit==0?2:0;
  for(g=0;g<2;g=g+1)for(k=0;k<3*HELD*512;k=k+1)store[g*3*HELD*512+k]=original(g,k/(HELD*512));
  for(k=0;k<3;k=k+1)begin generation[k]=0;gone[k]=0;end
  if(event_number==CHAIN)unit=0;
  repeat(5)@(posedge clk);reset_n=1;repeat(20)@(posedge clk);client_up=1;repeat(60)@(posedge clk);
`ifdef SIDI
  // The host is one thread: it takes the first images as it takes the others.
  for(k=0;k<3;k=k+2)begin order_unit=k;order_present=1;ordered=0;order=1;wait(ordered);order=0;end ordered=0;wait(run);repeat(3000)@(posedge clk);
`else
  announce(0,1);announce(2,1);
`endif
  generation[0]=0;generation[2]=0;repeat(300)@(posedge clk);
  io(1,2,8'h08);io(1,2,8'h1c);io(1,7,0);while(!irq)@(posedge clk);for(k=0;k<4;k=k+1)begin out5(8'h08);get_results();end
  out5(8'h03);out5(8'hdf);out5(8'h02);seek(1);seek(0);io(0,7,0);if(rd[7])bad("the change line is up before the change");
  // Both units read.
  transfer_unit(0,0,1,0,original(0,0),ok);if(!ok)bad("the floppy does not read at the start");
  transfer_unit(2,0,1,0,original(0,2),ok);if(!ok)bad("the fixed disk does not read at the start");
  if(event_number==CHAIN&&phase==2)unseen_change();
  if(event_number==CHAIN)chain();
`ifndef SIDI
  if(event_number==RESET)reset_case();
  if(event_number==PAUSE)pause_case();
  if(event_number==RESTART)restart_case();
  if(event_number==STAY)stay_case();
`endif
  // Four sectors, and the event in the second.
  bytes=0;
  fork
   transfer_unit(unit,4,4,!reading,reading?original(0,unit):8'hbb,ok);
   begin
    wait(bytes>=512);repeat(2)@(posedge clk);
    case(phase)
     WAITING:begin wait(sd_ack==0);stop=1;wait(parked);wait(asked);repeat(100)@(posedge clk);act();stop=0;end
     BETWEEN:begin wait(!service_pending&&!(|sd_wr)&&!(|sd_rd)&&sd_ack==0);act();end
     LEAVING:begin wait(leaving);
`ifdef SIDI
      if(gap>0)repeat(gap)@(posedge clk);
`endif
      act();end
     // The host has just written a sector, or read it back: one after the other.
     WRITTEN:begin wait(sd_ack[unit]&&hw);act();end
     VERIFIED:begin wait(sd_ack[unit]&&!hw);act();end
     default:begin wait(sd_ack[unit]);act();end
    endcase
   end
  join
  if(!happened)bad("the event did not happen");
  if(event_number<=SWAP&&ok)bad("the command ends without an error");
  if(event_number==PROTECT&&!ok&&unit==0)bad("a write that had started fails when the drive is protected");
  if(event_number==PROTECT&&unit==2)begin
   // The protection is looked at when each sector starts.
   if(ok)bad("the protection waits for the end of the command");
   // On the SiDi the option takes some time to arrive: the next sector may have
   // started, and then it is written whole.
`ifdef SIDI
   if(phase==BETWEEN&&count_of(0,2,5,8'hbb)!=0&&count_of(0,2,5,8'hbb)!=512)bad("a sector is split");
   if(count_of(0,2,4,8'hbb)!=512||phase!=BETWEEN&&count_of(0,2,5,8'hbb)!=512)bad("a sector that had started is not written");
`else
   if(count_of(0,2,4,8'hbb)!=512||count_of(0,2,5,8'hbb)!=(phase==BETWEEN?0:512))bad("a sector that had started is not written, or one after the protection is");
`endif
  end
  if(event_number==OTHER&&!ok)bad("a change in the other drive gives an error");
  repeat(3000)@(posedge clk);
  if(event_number<=SWAP)for(k=0;k<HELD;k=k+1)begin
   if(count_of(1,unit,k,original(1,unit))!=512)bad($sformatf("sector %0d of the new image is changed",k));
   if(count_of(0,unit,k,original(0,unit))!=512&&count_of(0,unit,k,8'hbb)!=512)bad($sformatf("sector %0d of the old image is split",k));
  end
  if(event_number==OTHER&&!reading)for(k=4;k<8;k=k+1)if(count_of(0,unit,k,8'hbb)!=512)bad("a written sector is missing");
  if(fault)bad("the image service has stopped");
  // The other unit goes on.
  g=event_number==OTHER?1:0;
  if(event_number==OTHER&&other==2)begin
   transfer_unit(2,9,1,0,original(1,2),ok);if(ok)bad("the changed fixed disk reads before a reset");
   machine_reset();
  end
  transfer_unit(other,9,1,0,original(g,other),ok);if(!ok)bad("the other drive does not read");
  if(!(event_number==PROTECT&&other==2))begin transfer_unit(other,9,1,1,8'hcc,ok);if(!ok||count_of(g,other,9,8'hcc)!=512)bad("the other drive does not write");end
  if(event_number==PROTECT)begin
   transfer_unit(unit,12,1,1,8'hdd,ok);if(ok||count_of(0,unit,12,original(0,unit))!=512)bad("the protected drive takes a write");
   transfer_unit(unit,12,1,0,original(0,unit),ok);if(!ok)bad("the protected drive does not read");
   protect_a=0;allow_writes=1;settle();
   transfer_unit(unit,12,1,1,8'hdd,ok);if(!ok||count_of(0,unit,12,8'hdd)!=512)bad("the drive does not write after the protection");
  end
  if(event_number==EJECT)begin transfer_unit(unit,9,1,1,8'hdd,ok);if(ok)bad("the empty drive takes a write");
   order=0;ordered=0;gone[unit]=0;order_present=1;order=1;wait(ordered);repeat(300)@(posedge clk);end
  if(event_number<=SWAP&&unit==0)begin
   io(0,7,0);if(!rd[7])bad("the change line is down after the change");
   // FORMAT without a read before it; the line falls with the next step.
   format_track(8'hf6,ok);if(!ok||count_of(1,0,17,8'hf6)!=512)bad("the new disk cannot be formatted");
   transfer_unit(0,20,1,1,8'hee,ok);if(!ok||count_of(1,0,20,8'hee)!=512)bad("the new disk takes no write");
   transfer_unit(0,20,1,0,8'hee,ok);if(!ok)bad("the new disk does not read");
   io(0,7,0);if(!rd[7])bad("the change line falls without a step");
   seek(1);io(0,7,0);if(rd[7])bad("the change line stays after a step");
  end
  if(event_number<=SWAP&&unit==2)begin
   transfer_unit(2,9,1,0,original(1,2),ok);if(ok)bad("the changed fixed disk reads before a reset");
   transfer_unit(2,9,1,1,8'hee,ok);if(ok||count_of(1,2,9,original(1,2))!=512)bad("the changed fixed disk takes a write before a reset");
   machine_reset();
   transfer_unit(2,9,1,0,original(1,2),ok);if(!ok)bad("the fixed disk does not read after the reset");
   transfer_unit(2,9,1,1,8'hee,ok);if(!ok||count_of(1,2,9,8'hee)!=512)bad("the fixed disk does not write after the reset");
  end
  $display("%s unit %0d event %0d phase %0d read %0d wrong %0d",wrong==0?"PASS":"FAIL",unit,event_number,phase,reading,wrong);$finish;
 end
`ifdef SIDI
 localparam integer LIMIT=300_000_000;
`else
 localparam integer LIMIT=60_000_000;
`endif
 initial begin #(LIMIT+64'd40*SWAP_EMPTY_CLOCKS);$display("FAIL unit %0d event %0d phase %0d read %0d: no end (bytes %0d, stopped %0d)",unit,event_number,phase,reading,bytes,fault);$finish;end
endmodule
`ifdef SIDI
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);
 assign outclk=inclk[0];
endmodule
`endif
