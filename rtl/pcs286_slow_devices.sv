// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Keyboard controller, IOC02, keyboard, PS/2 mouse and WD37C65 floppy
// controller of the PCS 286 on one microcontroller (palim_slow_engine), for a
// board short of logic. The program, firmware/pcs286_slow.asm, does what
// pcs286_m5l8042_243p, palim_ioc02, pcs286_set2_keyboard, pcs286_ps2_mouse and
// palim_wd37c65 describe; docs/slow-devices.md lists what differs.
//
// Here is only what the bus or a line needs at once:
// - Every register the processor or a DMA cycle reads or writes is a byte of
//   the engine's data memory, reached through its second port: addresses
//   140h + {write, floppy, port bits 3-0}. Bytes from the image service and
//   from the host keyboard and mouse enter the same way.
// - Flags: IBF, OBF and F1 of the 8042; RQM, and the event of an access the
//   program has to look at; DRQ2 with its time limit and T/C; image request.
// - Lines: A20, reset, IRQ1, IRQ12, IRQ6 and five bits of 8042 port 2.
// An access while a floppy event is not yet taken waits for it.
`timescale 1ns/1ps
module pcs286_slow_devices #(parameter FDC_ENABLE=1,
 // Service ticks (1 us) of the program's timer, 125 us.
 parameter integer TIMER_TICKS=125)(
 input wire clk,reset,service_tick,
 // One byte access per access pulse, only while idle: done one clock later,
 // with the byte. floppy: ports 3F0h-3F7h, else 60h, 64h, 68h, 6Ah, 6Ch.
 input wire access,writing,debug,floppy,input wire [3:0] address,input wire [7:0] wdata,
 output wire idle,output reg done,output wire [7:0] rdata,
 output wire a20,reset_level,irq1,irq12,output reg [7:0] p2,
 // Host keyboard and mouse, one byte at a time. kind 0: a set 2 byte of the
 // keyboard; 1, 2, 3: a mouse packet {0, 0, Y8, X8, 0, middle, right, left},
 // X, Y, in this order.
 input wire input_valid,output wire input_ready,input wire [1:0] input_kind,input wire [7:0] input_data,
 // Floppy: IRQ6, DRQ2 and the DMA cycle, as pcs286_wd37c65_floppy.
 output wire irq6,dreq,
 input wire dack_valid,input wire [1:0] dack_type,input wire [7:0] dack_wdata,
 output reg dack_done,output wire [7:0] dack_rdata,input wire dack_end,dack_tc,
 input wire media_present,media_720,media_writable,
 // The motor of drive A as the DOR has it, and one clock for each step pulse
 // of its head: for the sounds of the drive, no part of the machine.
 output reg drive_motor=0,output reg drive_step=0,
 output reg media_valid,input wire media_ready,output wire [20:0] media_address,output reg media_write,output wire [7:0] media_wdata,
 input wire media_rsp_valid,output wire media_rsp_ready,input wire [7:0] media_rdata,input wire media_error);
 // ---- Engine and memories.
 wire [10:0] rom_address;wire rom_enable;wire [19:0] instruction;
 wire [9:0] ram_address;wire ram_write;wire [7:0] ram_wdata,ram_rdata;
 wire [13:3] flags;wire [7:0] choice;
 palim_slow_engine engine(.clk(clk),.reset(reset),.rom_address(rom_address),.rom_enable(rom_enable),.instruction(instruction),
  .ram_address(ram_address),.ram_write(ram_write),.ram_wdata(ram_wdata),.ram_rdata(ram_rdata),.flags(flags),.choice(choice));
 reg [5:0] cell_address;reg [7:0] cell_wdata;reg cell_write;wire [7:0] cell_q;
 pcs286_slow_program program_memory(.clk(clk),.enable(rom_enable),.address(rom_address),.q(instruction));
 pcs286_slow_data data_memory(.clk(clk),.a_address(ram_address),.a_write(ram_write),.a_wdata(ram_wdata),.a_q(ram_rdata),
  .b_address({4'b0101,cell_address}),.b_write(cell_write),.b_wdata(cell_wdata),.b_q(cell_q));
 // ---- Port writes of the program: data memory 110h-11Fh.
 wire port_write=ram_write&&!ram_address[9]&&ram_address[8:4]==5'h11;
 wire ack=port_write&&ram_address[3:0]==4'd0,go=port_write&&ram_address[3:0]==4'd1;
 reg [3:0] lines;reg [2:0] fdc_lines;reg [1:0] rate;reg [7:0] address0,address1,media_byte;reg [4:0] address2;
 always @(posedge clk)begin
  if(port_write)case(ram_address[3:0])
   4'd2:lines<=ram_wdata[3:0];
   4'd3:p2<=ram_wdata;
   4'd4:fdc_lines<=ram_wdata[2:0];
   4'd5:rate<=ram_wdata[1:0];
   4'd6:address0<=ram_wdata;
   4'd7:address1<=ram_wdata;
   4'd8:address2<=ram_wdata[4:0];
   4'd9:media_byte<=ram_wdata;
   default:begin end
  endcase
  if(reset)begin lines<=4'b0011;p2<=8'hff;fdc_lines<=0;end
 end
 assign media_address={address2,address1,address0};assign media_wdata=media_byte;
 always @(posedge clk)begin
  drive_step<=port_write&&ram_address[3:0]==4'd10;
  if(access&&writing&&floppy&&address[2:0]==3'd2)drive_motor<=wdata[4]&&wdata[2];
  if(reset)drive_motor<=0;
 end
 // ---- Second port: an image byte cannot wait, then a DMA cycle, then the
 // processor, then the host keyboard and mouse.
 reg ibf,obf,f1,rqm,event_wait,event_write;reg [1:0] event_address;
 reg absent,offer,armed,overrun,tc,dack_wait,engaged,media_busy,media_bad,started,input_wait,is_mouse,timer;
 wire media_take=media_rsp_valid&&FDC_ENABLE;
 wire dack_take=FDC_ENABLE&&dack_valid&&!dack_wait&&!media_take;
 assign media_rsp_ready=1'b1;
 assign idle=started&&!event_wait&&!media_take&&!dack_take&&!done;
 assign input_ready=started&&!input_wait&&!media_take&&!dack_take&&!access;
 wire input_take=input_valid&&input_ready;
 wire ioc=address[3]&&!floppy;
 // The IOC02 data latch takes a byte only while control bits 4-3 are 11, and
 // reads back with bit 5 inverted.
 reg latch_open;
 always @*begin
  cell_address={writing||ioc,floppy,address};
  cell_write=access&&writing&&!(ioc&&address[1]&&!latch_open);
  cell_wdata=wdata^{2'b0,ioc&&address[1],5'b0};
  if(!access)begin cell_address={4'b1110,input_kind};cell_write=input_take;cell_wdata=input_data;end
  if(dack_take)begin cell_address={dack_type[1],5'b10101};cell_write=dack_type[1]&&offer;cell_wdata=dack_wdata;end
  if(media_take)begin cell_address=6'b011101;cell_write=!media_write;cell_wdata=media_rdata;end
 end
 wire kbc_access=access&&!floppy&&!address[3];
 wire data_access=access&&floppy&&address[2:0]==3'd5;
 wire serve=offer&&(data_access||dack_take);
 // ---- What a read returns besides the memory: IBF, OBF and F1 in the 8042
 // status (bits 1, 0, 3), RQM in bit 7 of the floppy main status.
 reg read_status,read_msr;
 wire offer_ready=offer&&fdc_lines[2];
 assign rdata={cell_q[7]&&!(read_msr&&!(rqm||offer_ready)),cell_q[6:4],read_status?f1:cell_q[3],cell_q[2],
  read_status?{ibf,obf}:cell_q[1:0]};
 assign dack_rdata=cell_q|{8{!engaged}};
 assign reset_level=!lines[0];assign a20=lines[1];assign irq1=obf&&lines[2];assign irq12=obf&&lines[3];
 // ---- Byte time of the disk in service ticks: 16 at 500 kbit/s, 27 at 300,
 // 32 at 250. The host has 13, 22 or 26 of them to take or give a byte.
 // The byte the program has prepared (armed) is offered at the next byte
 // time; after T/C no more bytes are offered.
 reg [4:0] byte_time;
 wire slow=rate!=2'b00,at300=rate==2'b01;
 wire due=service_tick&&byte_time==0;
 wire late=service_tick&&offer&&byte_time=={2'b00,slow,!at300,!slow||at300};
 assign dreq=FDC_ENABLE&&offer&&!fdc_lines[2]&&fdc_lines[1];
 assign irq6=FDC_ENABLE&&(fdc_lines[0]||offer_ready)&&fdc_lines[1];
 reg [6:0] divider;
 assign flags={tc,overrun,media_busy,armed||offer||dack_wait,event_wait,input_wait&&is_mouse,input_wait&&!is_mouse,timer,f1,obf,ibf};
 // A disk that has been out counts as out until the program has seen it, which
 // is between two commands: the rest of a command does not go to a new disk.
 wire disk_in=media_present&&!absent;
 assign choice={absent,event_address,event_write,media_writable,media_720,disk_in,media_bad};
 always @(posedge clk)begin
  done<=access;read_status<=!floppy&&!writing&&address[2:0]==3'd4;read_msr<=access&&!writing&&floppy&&address[2:0]==3'd4;
  dack_done<=dack_take;
  // Set and clear by the program, then the events: an event wins.
  if(ack&&ram_wdata[0])ibf<=0;
  if(ack&&(ram_wdata[1]))input_wait<=0;
  if(ack&&ram_wdata[2])timer<=0;
  if(go&&ram_wdata[0])obf<=1;
  // The bus opens when the program has written every register once.
  if(port_write&&ram_address[3:0]==4'd4)started<=1;
  if(kbc_access&&writing)begin ibf<=1;f1<=address[2];end
  if(kbc_access&&!writing&&!debug&&!address[2])obf<=0;
  if(access&&ioc&&!address[1]&&!address[2]&&writing)latch_open<=wdata[4:3]==2'b11;
  if(input_take&&input_kind[1]==input_kind[0])begin input_wait<=1;is_mouse<=input_kind[0];end
  if(service_tick)begin
   divider<=divider-1'b1;
   if(divider==0)begin divider<=7'(TIMER_TICKS-1);timer<=1;end
  end
  if(FDC_ENABLE)begin
   if(ack&&ram_wdata[3])event_wait<=0;
   if(ack&&ram_wdata[4])begin offer<=0;armed<=0;tc<=0;overrun<=0;end
   // A disk may be out for one clock only: kept until the program has seen it.
   if(ack&&ram_wdata[5])absent<=0;
   if(!media_present)absent<=1;
   if(go&&ram_wdata[1])rqm<=1;
   if(go&&ram_wdata[2])armed<=1;
   if(go&&ram_wdata[3])begin media_valid<=disk_in;media_busy<=disk_in;media_bad<=!disk_in;media_write<=ram_wdata[5];end
   // Every write and every read of the data register and of 3F7h is an
   // event, but a byte that serves the execution phase is none. A read of
   // the main status is one only in a reset, when its bit 7 is stored as 0:
   // it can end it (WD37C65 Base mode).
   if(access&&floppy&&(writing||address[0])&&!(data_access&&offer_ready)||read_msr&&!cell_q[7])begin
    event_wait<=1;event_write<=writing&&!read_msr;event_address<={2{!read_msr}}&address[1:0];
   end
   if(data_access)rqm<=0;
   if(service_tick)byte_time<=byte_time-(byte_time!=0);
   if(due&&armed)begin byte_time<={slow,1'b1,!at300,1'b1,!at300};armed<=0;offer<=!tc;end
   if(late)begin offer<=0;overrun<=1;end
   if(serve)begin offer<=0;overrun<=overrun;end
   if(dack_take)begin dack_wait<=1;engaged<=dreq;end
   if(dack_end)begin dack_wait<=0;if(dack_tc&&(dack_wait?engaged:dreq))tc<=1;end
   if(media_valid&&media_ready)media_valid<=0;
   if(media_take)begin media_busy<=0;media_bad<=media_error||!disk_in;end
  end
  if(reset)begin
   absent<=0;done<=0;dack_done<=0;ibf<=0;obf<=0;f1<=0;started<=0;latch_open<=0;input_wait<=0;timer<=0;divider<=0;
   offer<=0;armed<=0;tc<=0;overrun<=0;rqm<=0;event_wait<=0;media_valid<=0;media_busy<=0;dack_wait<=0;byte_time<=0;
  end
 end
endmodule
