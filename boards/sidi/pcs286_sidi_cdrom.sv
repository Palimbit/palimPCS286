// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// A second IDE channel in a slot of the PCS 286 on the SiDi: 170h-177h and
// 376h, with one device, device 0, an ATAPI CD-ROM whose packet commands the
// SiDi microcontroller answers. Device 1 is absent. 377h is not decoded.
// The accesses to the channel's ports stay here and the rest go on, one
// access at a time.
//
// The device (ATA/ATAPI-4, T13/1153D revision 18):
// - After reset, SRST and DEVICE RESET the command block holds the signature
//   of a packet device (9.1): count 01h, number 01h, cylinder EB14h; Error is
//   01h and Status 00h (9.2, 9.3, 9.4).
// - PACKET (A0h) and IDENTIFY PACKET DEVICE (A1h) go to the microcontroller.
//   The device itself answers DEVICE RESET (08h), EXECUTE DEVICE DIAGNOSTIC
//   (90h), IDENTIFY DEVICE (ECh: aborted, with the signature, 8.12.5.2), SET
//   FEATURES (EFh) for the PIO transfer modes, and aborts every other command.
//   PACKET with the DMA bit of Features is aborted: there is no DMA.
// - Data go in blocks of at most BUFFER_BYTES, one DRQ each. When the host has
//   read the last block of a packet command the device shows interrupt reason
//   3, DRDY, and raises the interrupt (9.11, figure 16).
// - With device 1 selected Status and Alternate Status read 00h, commands
//   other than 90h are ignored and the interrupt line is low (9.16.1).
//
// The microcontroller (frames of its data select; fw_* are their bytes in
// clk, sck_* the frame as its own clock sees it):
//   00h       poll. The reply to the first byte of every frame has bit 2
//             (a command waits, or the block it wrote has been read) and bit
//             3 (the host has written the block it asked for).
//   80h       reads the command block: bytes 7, 9, ... 21 are registers 0-7,
//             bit 0 of byte 18 is the channel (1: its units 2 and 3).
//   90h       writes Error, count, number and cylinder: bytes 9, 11, ... 17.
//   A0h       writes a block for the host, from byte 6.
//   B0h       reads the block the host wrote, from byte 6.
//   F0h       byte 1: 80h the command is over, 20h packet data, 10h
//             interrupt, 08h data for the host follow, 04h the host is to
//             write data, 01h error.
//   FAh       units present: not used.
//   C0h       bit 0 of the reply: the audio of one more sector fits.
//   D0h       a sector of audio (pcs286_sidi_cdda).
// A block the microcontroller wrote is shown to the host by the F0h frame
// that follows it. The byte count limit the microcontroller reads is that of
// the host, at most BUFFER_BYTES and even (0 and FFFFh read as BUFFER_BYTES).
//
// The two status bits are levels of clk read by the microcontroller's clock,
// which only runs inside a frame. Every A0h and F0h frame is counted on that
// clock when its first byte ends, and again in clk when its bytes have had
// their effect; while the two counts differ the bits read 0. So neither bit
// can be read as it was before such a frame.
//
// A host that resets the device while the microcontroller works on a command
// leaves it working: until it ends that command its writes are dropped, bit 2
// reads 1 and bit 3 reads 0, and a new command of the host waits.
`timescale 1ns/1ps
module pcs286_sidi_cdrom #(parameter integer BUFFER_BYTES=2048)(
 // power_on: once. reset: the machine's reset, the device's hardware reset.
 // fitted: the card is in its slot; without it its ports go on.
 input wire clk,power_on,reset,fitted,
 input wire io_valid,io_write,input wire [15:0] io_port,io_wdata,
 output wire io_ready,io_rsp_valid,input wire io_rsp_ready,output wire [15:0] io_rdata,output wire [1:0] io_error,
 output wire next_valid,input wire next_ready,next_rsp_valid,output wire next_rsp_ready,
 input wire [15:0] next_rdata,input wire [1:0] next_error,
 output wire irq,
 input wire fw_valid,fw_sof,input wire [7:0] fw_data,
 input wire sck,sck_reset,sck_enable,sck_first,input wire [7:0] sck_byte,sck_command,input wire [10:0] sck_count,
 output reg [7:0] sck_reply,
 // Audio plays: from the first command that reads or plays the disc after a
 // reset on. audio_room: the answer to C0h.
 output reg audio=0,input wire audio_room);
 localparam integer AB=$clog2(BUFFER_BYTES);
 // BUFFER_BYTES is a power of two.
 localparam [AB:0] FULL={1'b1,{AB{1'b0}}};
 localparam [15:0] LIMIT=16'd1<<AB;
 // ---- The slot.
 wire command_block=io_port[15:3]==13'h002e,control_block=io_port==16'h0376;
 wire card=fitted&&(command_block||control_block);
 reg owner=0,reply=0;reg [15:0] rdata=0;
 wire strobe=io_valid&&card&&!reply;
 assign next_valid=io_valid&&!card;
 assign io_ready=card?!reply:next_ready;
 assign io_rsp_valid=owner?reply:next_rsp_valid;
 assign io_rdata=owner?rdata:next_rdata;assign io_error=owner?2'd0:next_error;
 assign next_rsp_ready=io_rsp_ready&&!owner;
 wire host_write=strobe&&io_write,host_read=strobe&&!io_write;
 wire [2:0] host_reg=io_port[2:0];
 // ---- The device.
 reg [7:0] error=8'h01,count=8'h01,number=8'h01,cyll=8'h14,cylh=8'heb,head=0,command=0;
 reg bsy=0,drdy=0,drq=0,err=0,nien=0,srst=0,interrupt=0,dma=0,mode=0;
 // pending: a command for the microcontroller. taken: it has read it and
 // not ended it. discard: what it does belongs to a command the host gave up.
 reg pending=0,taken=0,discard=0;
 // to_host: the block is the host's to read. loading: the microcontroller is
 // writing it. unread: from then until the host has read it. last: the
 // command ends with this block, with ERR as last_error. written: the host
 // has written the block that was asked for.
 reg to_host=0,packet=0,loading=0,unread=0,last=0,last_error=0,written=0,low_valid=0;
 reg [AB:0] pointer=0,length=0;reg [7:0] low=0;
 wire device=head[4];
 wire [7:0] status=device?8'h00:{bsy||srst,drdy,1'b0,drdy,drq,2'b0,err};
 assign irq=interrupt&&!nien&&!device&&fitted;
 // The command frames in clk.
 reg [7:0] fw_command=0;reg [4:0] fw_index=0;
 wire fw_byte=fw_valid&&!fw_sof;
 wire fw_status=fw_byte&&fw_command==8'hf0&&fw_index==1;
 wire fw_payload=fw_byte&&fw_command==8'ha0&&fw_index>=6&&!discard&&loading&&pointer!=FULL;
 wire fw_registers=fw_byte&&fw_command==8'h90&&!discard;
 wire fw_taking=fw_valid&&fw_sof&&fw_data==8'h80,fw_ending=fw_status&&fw_data[7];
 // The buffer: words on the host's side, read in bytes by the
 // microcontroller's clock.
 wire [15:0] q,sck_q;reg sck_high=0;
 wire data_access=strobe&&command_block&&host_reg==0&&drq&&!device;
 wire host_put=data_access&&io_write&&!to_host,host_get=data_access&&!io_write&&to_host;
 // IDENTIFY PACKET DEVICE word 49: LBA and no DMA, whatever is sent.
 wire [7:0] fw_high=(!packet&&pointer=={{(AB-6){1'b0}},7'd98}) ? 8'h02 : fw_data;
 wire fw_word=fw_payload&&low_valid;
 // An odd block ends in a word whose high byte is not data.
 wire fw_tail=fw_status&&!discard&&loading&&low_valid;
 wire [15:0] buffer_in=fw_word?{fw_high,low}:fw_tail?{8'h00,low}:io_wdata;
 wire buffer_write=host_put||fw_word||fw_tail;
 wire [10:0] sck_index=sck_count-11'd5;
 // Quartus makes one block with two ports of it only when it is named; any
 // other tool takes the description below.
`ifdef ALTERA_RESERVED_QIS
 altsyncram #(.operation_mode("BIDIR_DUAL_PORT"),.intended_device_family("Cyclone IV E"),.ram_block_type("M9K"),
  .width_a(16),.widthad_a(AB-1),.numwords_a(BUFFER_BYTES/2),.width_b(16),.widthad_b(AB-1),.numwords_b(BUFFER_BYTES/2),
  .outdata_reg_a("UNREGISTERED"),.outdata_reg_b("UNREGISTERED"),.address_reg_b("CLOCK1"),.indata_reg_b("CLOCK1"),
  .wrcontrol_wraddress_reg_b("CLOCK1"),.clock_enable_input_a("BYPASS"),.clock_enable_output_a("BYPASS"),
  .clock_enable_input_b("NORMAL"),.clock_enable_output_b("BYPASS"),.read_during_write_mode_port_a("OLD_DATA"),
  .power_up_uninitialized("FALSE")) buffer(
  .clock0(clk),.address_a(pointer[AB-1:1]),.wren_a(buffer_write),.data_a(buffer_in),.q_a(q),
  .clock1(sck),.clocken1(sck_enable),.address_b(sck_index[AB-1:1]),.wren_b(1'b0),.data_b(16'd0),.q_b(sck_q));
`else
 reg [15:0] buffer[0:BUFFER_BYTES/2-1];reg [15:0] q_a=0,q_b=0;
 always @(posedge clk)begin
  if(buffer_write)buffer[pointer[AB-1:1]]<=buffer_in;
  q_a<=buffer[pointer[AB-1:1]];
 end
 always @(posedge sck)if(sck_enable)q_b<=buffer[sck_index[AB-1:1]];
 assign q=q_a;assign sck_q=q_b;
`endif
 wire [AB:0] advanced=pointer+{{(AB-1){1'b0}},2'd2};
 wire block_done=advanced>=length;
 // The frames whose effect the status bits wait for, acknowledged one clock
 // after the levels have changed.
 reg mark=0,marked=0,done=0,level_command=0,level_written=0;
 wire [15:0] limit={cylh,cyll};
 wire unlimited=limit==0||limit>LIMIT;
 task signature;begin count<=8'h01;number<=8'h01;cyll<=8'h14;cylh<=8'heb;end endtask
 task give_up;begin
  audio<=0;
  pending<=0;command<=0;loading<=0;unread<=0;last<=0;written<=0;drq<=0;low_valid<=0;
  if((taken||fw_taking)&&!fw_ending)discard<=1;
 end endtask
 task aborted;begin error<=8'h04;err<=1;drdy<=1;bsy<=0;interrupt<=1;end endtask
 always @(posedge clk)begin
  if(strobe)begin
   reply<=1;
   case({control_block,host_reg})
    0:rdata<=q;1:rdata<={8'hff,error};2:rdata<={8'hff,count};3:rdata<={8'hff,number};
    4:rdata<={8'hff,cyll};5:rdata<={8'hff,cylh};6:rdata<={8'hff,head};7,14:rdata<={8'hff,status};
    default:rdata<=16'hffff;
   endcase
  end else if(reply&&io_rsp_ready)reply<=0;
  if(io_valid&&io_ready)owner<=card;
  if(fw_valid)begin
   if(fw_sof)begin fw_command<=fw_data;fw_index<=1;end
   else if(!(&fw_index))fw_index<=fw_index+1'b1;
  end
  mark<=fw_status||(fw_valid&&fw_sof&&fw_data==8'ha0);marked<=mark;
  if(marked)done<=!done;
  level_command<=discard||(pending&&!unread);level_written<=written&&!discard;
  // ---- The microcontroller.
  if(fw_valid&&fw_sof)begin
   if(fw_taking)begin taken<=1;if(!pending)discard<=1;end
   if(fw_data==8'ha0&&!discard)begin loading<=1;unread<=1;pointer<=0;low_valid<=0;end
   if(fw_data==8'hb0)written<=0;
  end
  if(fw_payload)begin
   low_valid<=!low_valid;low<=fw_data;
   if(low_valid)pointer<=advanced;
  end
  if(fw_registers)begin
   if(fw_index==9)error<=fw_data;
   if(!(drq&&to_host))case(fw_index)
    11:count<=fw_data;13:number<=fw_data;15:cyll<=fw_data;17:cylh<=fw_data;
    default:;
   endcase
  end
  if(fw_status)begin
   if(discard)begin if(fw_data[7])begin discard<=0;taken<=0;end end
   else begin
    // The device answers: DRDY from the first answer after a reset on.
    drdy<=1;
    if(fw_data[3])begin to_host<=1;packet<=fw_data[5];end
    if(fw_data[2])begin
     to_host<=0;packet<=fw_data[5];pointer<=0;written<=0;
     length<=count[0] ? {{(AB-3){1'b0}},4'd12} : unlimited ? FULL : limit[AB:0];
     if(!count[0]&&limit==0)written<=1;else begin drq<=1;bsy<=0;end
     if(fw_data[4])interrupt<=1;
    end
    if(loading)begin
     // The block is whole: the host may read it.
     loading<=0;low_valid<=0;pointer<=0;length<=low_valid?advanced:pointer;
     drq<=1;bsy<=0;last<=fw_data[7];last_error<=fw_data[0];
     if(fw_data[4])interrupt<=1;
    end else if(fw_data[7])begin
     if(drq&&to_host)begin last<=1;last_error<=fw_data[0];end
     else begin
      drq<=0;bsy<=0;err<=fw_data[0];written<=0;
      if(command==8'ha0)count<=8'h03;
      if(fw_data[4])interrupt<=1;
     end
    end
    if(fw_data[7])begin pending<=0;taken<=0;command<=0;end
   end
  end
  // ---- The host.
  if(host_read&&command_block&&host_reg==7&&!device)interrupt<=0;
  // The operation code is the first byte of the packet: READ (10), READ (12),
  // PLAY AUDIO (10), MSF and TRACK INDEX.
  if(host_put&&count[0]&&pointer==0&&(io_wdata[6:0]==7'h28||io_wdata[7:0]==8'h45||io_wdata[7:1]==7'h24||io_wdata[7:0]==8'h47))audio<=1;
  if(host_put||host_get)begin
   pointer<=advanced;
   if(block_done)begin
    drq<=0;
    if(!to_host)begin bsy<=1;written<=1;end
    else begin
     unread<=0;
     if(!last)bsy<=1;
     else begin
      last<=0;err<=last_error;
      if(packet)begin count<=8'h03;interrupt<=1;end
     end
    end
   end
  end
  if(host_write&&control_block)begin nien<=io_wdata[1];srst<=io_wdata[2];end
  if(host_write&&command_block&&!srst)case(host_reg)
   1:begin dma<=io_wdata[0];mode<=io_wdata[7:0]==8'h03;end
   2:count<=io_wdata[7:0];3:number<=io_wdata[7:0];4:cyll<=io_wdata[7:0];5:cylh<=io_wdata[7:0];6:head<=io_wdata[7:0];
   7:if(io_wdata[7:0]==8'h90)begin
     // EXECUTE DEVICE DIAGNOSTIC, for both devices (8.9, 9.5).
     give_up;signature;head<=0;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=1;
    end else if(!device)begin
     if(io_wdata[7:0]==8'h08)begin
      // DEVICE RESET (8.7, 9.4): DEV stays, no interrupt.
      give_up;signature;error<=8'h01;bsy<=0;drdy<=0;err<=0;interrupt<=0;
     end else if(!bsy&&!drq)begin
      interrupt<=0;err<=0;
      case(io_wdata[7:0])
       8'ha0:if(dma)aborted;else begin bsy<=1;pending<=1;command<=8'ha0;end
       8'ha1:begin bsy<=1;pending<=1;command<=8'ha1;end
       8'hec:begin signature;aborted;end
       // SET FEATURES, set transfer mode: PIO default and PIO modes.
       8'hef:if(mode&&(count[7:1]==0||count[7:3]==5'b00001))begin drdy<=1;interrupt<=1;end else aborted;
       default:aborted;
      endcase
     end
    end
   default:;
  endcase
  // SRST (9.3): BSY while it is set; then the signature.
  if(reset||srst)begin
   give_up;signature;error<=8'h01;head<=0;bsy<=0;drdy<=0;err<=0;interrupt<=0;dma<=0;mode<=0;
   to_host<=0;packet<=0;pointer<=0;length<=0;
  end
  if(reset)begin nien<=0;srst<=0;reply<=0;owner<=0;end
  if(power_on)begin taken<=0;discard<=0;fw_command<=0;fw_index<=0;mark<=0;marked<=0;done<=0;level_command<=0;level_written<=0;end
 end
 // ---- The microcontroller's clock.
 reg event_count=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg done_meta=0,done_sync=0,command_meta=0,command_sync=0,written_meta=0,written_sync=0,room_meta=0,room_sync=0;
 always @(posedge sck or posedge sck_reset)
  if(sck_reset)begin event_count<=0;done_meta<=0;done_sync<=0;command_meta<=0;command_sync<=0;written_meta<=0;written_sync<=0;room_meta<=0;room_sync<=0;end
  else begin
   done_meta<=done;done_sync<=done_meta;command_meta<=level_command;command_sync<=command_meta;
   room_meta<=audio_room;room_sync<=room_meta;written_meta<=level_written;written_sync<=written_meta;
   if(sck_enable&&sck_first&&(sck_byte==8'ha0||sck_byte==8'hf0))event_count<=!event_count;
  end
 always @(posedge sck)if(sck_enable)sck_high<=sck_index[0];
 wire settled=event_count==done_sync;
 wire [15:0] told=unlimited ? LIMIT : limit==16'd1 ? limit : {limit[15:1],1'b0};
 always @*begin
  sck_reply=0;
  if(sck_first)sck_reply={4'b0,written_sync&&settled,command_sync&&settled,2'b0};
  else case(sck_command)
   8'h80:case(sck_count)
    11:sck_reply=count;13:sck_reply=number;15:sck_reply=told[7:0];17:sck_reply=told[15:8];
    18:sck_reply=8'h01;19:sck_reply=head;21:sck_reply=command;
    default:sck_reply=0;
   endcase
   8'hc0:sck_reply={7'd0,room_sync};
   8'hb0:if(sck_count>=6)sck_reply=sck_high?sck_q[15:8]:sck_q[7:0];
   default:sck_reply=0;
  endcase
 end
endmodule
