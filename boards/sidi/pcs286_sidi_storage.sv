// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Commands of the SiDi microcontroller, and the images on its SD card.
// One 512-byte buffer serves drive A, the fixed disk and the battery file,
// one sector at a time: a request for another sector first writes a changed
// one back.
// The battery file holds the 64 bytes of the DS1287 in its first bytes. It is
// read before the machine leaves reset after the file is inserted, and
// written once the guest has changed a byte and neither the clock chip is
// written nor the drives work for 0.35 s.
// Command numbers: 01h buttons, 04h mouse, 05h keyboard, 15h/1Eh status,
// 16h sector request poll, 17h/18h sector data, 1Ch image inserted, 1Dh its
// size, 23h unit of the transfer; 53h-55h file download; 20h-3Fh menu
// picture from the line in bits 2-0 on, over as many lines as are sent;
// 40h-43h menu shown (bit 0; bit 1 only tells that the menu takes the keys).
// CDROM: the menu has an entry for a disc image and the microcontroller is
// told of an ATAPI CD-ROM as the first device of a second IDE channel
// (pcs286_sidi_cdrom). The frames of its data select go out as they come
// (cd_valid, cd_sof, cd_data, in clk) and are answered from outside (cd_*
// on cd_clock, pcs286_sidi_spi data_*). The microcontroller announces a
// disc image with the commands of an image in slot 1, the fixed disk's:
// such an announcement is the disc's, and changes nothing here, when the
// last file index (55h) was that of the disc's menu entry, 3. Taking a disc
// out and taking the fixed disk's image out are the same commands, with no
// index: the module keeps which of the four cases (no image, a disc, a fixed
// disk image, both) the microcontroller may be in, and the fixed disk goes
// only when none of them has its image. An image in slot 3 changes nothing
// either.
// The microcontroller moves one whole sector or changes an image, never both
// at once, and tells of the change (1Ch) after it: a request it has not
// started then would be served from the new image. The request is taken back,
// and what waits for it gets an error. Putting a fixed disk image in, another in
// its place or taking it out resets the machine, as the menu entry does. The
// drive is empty in the one clock between the change and the reset, and drops
// the command under way: nothing meant for the old image goes to the new one.
// With a disc and a fixed disk image in, the first one taken out changes nothing
// here, for it may be the disc; the second resets the machine.
`timescale 1ns/1ps
module pcs286_sidi_storage #(
 // The keyboard and mouse bytes go out as they come, on key_data, with their
 // kind on mouse_buttons[1:0] (pcs286_slow_devices input_kind).
 parameter SLOW_ENGINE=0,CDROM=0,
 // A disk that leaves drive A keeps the drive empty for this time, also when
 // another image takes its place at once: longer than the BIOS and DOS repeat
 // a command, or a file being copied would go on on the new disk. In pulses of
 // slow_tick, 131071 at most.
 parameter integer SWAP_EMPTY_TICKS=0)(input wire clk,reset,slow_tick,sck,mosi,ss_data_n,ss_osd_n,ss_user_n,output wire miso,
 output reg run=0,output wire [2:0] ram_mib,output wire [1:0] volume,
 // Menu options: cpu_fast 16 MHz instead of 12; speaker on, sound card (0 Sound Blaster, 1 AdLib, 2 none), its
 // IRQ (0: 5, 1: 7), CD-ROM drive fitted.
 output wire speaker_on,output wire [1:0] sound_card,output wire sound_irq7,cd_fitted,cpu_fast,
 // The expanded memory card fitted; the sounds of the drives: 0 Normal, 1 Low,
 // 2 High, 3 off.
 output wire ems_fitted,output wire [1:0] drive_volume,
 output reg flush=0,output reg failed=0,
 output reg load_valid=0,input wire load_ready,output reg [15:0] load_word=0,load_data=0,
 // What the BIOS file has after its 65,536 words: the 4,096 bytes of the
 // sound card's DSP program, as they come. sound_valid: all of them came.
 output wire sound_write,output wire [11:0] sound_address,output wire [7:0] sound_data,output reg sound_valid=0,
 output wire osd_write,output wire [10:0] osd_address,output wire [7:0] osd_data,output reg osd_enabled=0,
 output wire key_valid,input wire key_ready,output wire [7:0] key_data,
 output reg mouse_event=0,output wire [2:0] mouse_buttons,output reg [8:0] mouse_dx=0,mouse_dy=0,
 output reg floppy_present=0,floppy_720=0,output wire floppy_writable,
 input wire floppy_valid,floppy_write,output wire floppy_ready,input wire [20:0] floppy_address,input wire [7:0] floppy_wdata,
 output reg floppy_rsp_valid=0,input wire floppy_rsp_ready,output wire [7:0] floppy_rdata,output wire floppy_error,
 output reg disk_present=0,disk_40=0,output wire disk_writable,
 input wire block_valid,output wire block_ready,input wire block_write,input wire [31:0] block_lba,
 output wire [7:0] block_read_index,input wire [15:0] block_read_data,
 output wire block_load_valid,output wire [7:0] block_load_index,output wire [15:0] block_load_data,
 // block_rsp_valid: one clock. Who waits for the answer takes it then.
 output wire block_rsp_valid,
 /* verilator lint_off UNUSEDSIGNAL */ input wire block_rsp_ready, /* verilator lint_on UNUSEDSIGNAL */
 output wire block_error,
 output wire battery_active,battery_address,battery_write,output wire [7:0] battery_data,
 input wire battery_busy,battery_changed,input wire [5:0] battery_index,input wire [7:0] battery_q,
 input wire cd_hold,output wire cd_valid,cd_sof,output wire [7:0] cd_data,
 output wire cd_clock,cd_reset,cd_enable,cd_first,output wire [7:0] cd_byte,cd_command,output wire [10:0] cd_count,input wire [7:0] cd_reply);
 wire rx_valid,rx_sof,frame_end,overflow,q_enable;wire [7:0] rx_data;wire [1:0] rx_channel;wire [9:0] q_address;
 reg host_read=0,host_write=0;reg [1:0] unit=0;reg [16:0] lba=0;wire [8:0] sector_q;
 // The menu of the microcontroller (tools/build_sidi.py reads this line).
 // The tool puts the date of the build in place of 000000.
 localparam CONF="PCS286;;S0U,IMG,Floppy A:;S1U,HDFIMG,Hard disk C:;P1,Machine;P1O3,CPU MHz,12,16;P1ODF,RAM,1M,2M,4M,512K,16M;P2,Drives;P2O1,Protect A,On,Off;P2O2,Protect C,On,Off;P3,Audio;P3O56,Volume,High,Max,Normal;P3O8,Speaker,On,Off;P4,System;P4F0,ROM,Load BIOS;P4S2U,NVR,Load CMOS;P5,About;P5TV,PCS 286 SiDi;P5TV,rtzor - palimbit.com;P5TV,GPL-3.0-or-later;P5TV,Version 0.1.0;P5TV,Build 000000;T0,Reset;";
 localparam CONF_CD="PCS286;;S0U,IMG,Floppy A:;S1U,HDFIMG,Hard disk C:;S3C,CUEISO,CD-ROM;P1,Machine;P1O3,CPU MHz,12,16;P1ODF,RAM,1M,2M,4M,512K,16M;P1O4,EMS 2MB,Off,On;P1O9A,Sound card,Sound Blaster,AdLib,None;P1OB,SB IRQ,5,7;P1OC,CD-ROM,On,Off;P2,Drives;P2O1,Protect A,On,Off;P2O2,Protect C,On,Off;P3,Audio;P3O56,Volume,High,Max,Normal;P3O8,Speaker,On,Off;P3OGH,Drive sound,Normal,Low,High,Off;P4,System;P4F0,ROM,Load BIOS;P4S2U,NVR,Load CMOS;P5,About;P5TV,PCS 286 SiDi;P5TV,rtzor - palimbit.com;P5TV,GPL-3.0-or-later;P5TV,Version 0.1.0;P5TV,Build 000000;P5TV,Third-party:;P5TV,JTOPL2: Jotego;P5TV,Drives: Campo+Bortolin;T0,Reset;";
 localparam integer CONF_LEN=CDROM!=0?$bits(CONF_CD)/8:$bits(CONF)/8;
 reg [7:0] command=0;reg [1:0] channel=0;reg [9:0] count=0;
 wire user=channel==2,file=channel==0;
 wire is_key=!rx_sof&&user&&command==8'h05,is_file=!rx_sof&&file&&command==8'h54;
 // Mouse packet: {0, 0, Y8, X8, 0, buttons}, X, Y.
 wire is_mouse=SLOW_ENGINE!=0&&!rx_sof&&user&&command==8'h04&&count<3;
 wire rx_ready=!(is_file&&load_valid)&&!cd_hold;
 wire take=rx_valid&&rx_ready,payload=take&&!rx_sof;
 pcs286_sidi_spi #(.CONF_LEN(CONF_LEN),.FEATURES(CDROM!=0?32'h00000200:32'h0)) spi(.clk(clk),.reset(reset),.sck(sck),.mosi(mosi),.ss_data_n(ss_data_n),.ss_osd_n(ss_osd_n),.ss_user_n(ss_user_n),.miso(miso),
  .rx_valid(rx_valid),.rx_ready(rx_ready),.rx_data(rx_data),.rx_channel(rx_channel),.rx_sof(rx_sof),.frame_end(frame_end),.overflow(overflow),
  .sector_read(host_read),.sector_write(host_write),.sector_unit(unit),.sector_lba({15'b0,lba}),
  .memory_address(q_address),.memory_data(sector_q),.memory_clock_enable(q_enable),
  .data_clock(cd_clock),.data_reset(cd_reset),.data_enable(cd_enable),.data_first(cd_first),.data_byte(cd_byte),.data_command(cd_command),.data_count(cd_count),.data_reply(cd_reply));
 assign cd_valid=take&&rx_channel==0;assign cd_sof=rx_sof;assign cd_data=rx_data;
 // Keys and mouse packets wait here: the keyboard takes no more bytes while
 // its buffer is full, and the port cannot wait, for sectors use it too. At
 // its end a frame goes in whole or not at all. Room is kept for released
 // keys: without the release the keyboard would repeat the key for ever.
 (* ramstyle="M9K, no_rw_check" *) reg [9:0] queue[0:31];
 reg [4:0] put=0,last=0,get=0;reg released=0,fetch=0,head_valid=0;reg [9:0] head;reg [2:0] buttons=0;
 wire [4:0] held=last-get,next=put+5'd1;
 wire enqueue=payload&&(is_key||is_mouse)&&next!=get;
 wire pointer=command==8'h04;
 wire admit=held<=(pointer ? 5'd6 : released ? 5'd20 : 5'd12);
 // The last key pressed and not released. While the menu is shown the
 // microcontroller sends no releases, not even that of the key that opened
 // it: when the menu opens, the release of this key goes into the queue.
 reg [7:0] down=0;reg down_e0=0,down_on=0,prefix=0,shown=0;reg [1:0] lift=0;
 wire [7:0] lift_data=lift==3?8'he0:lift==2?8'hf0:down;
 always @(posedge clk)begin
  shown<=osd_enabled;
  if(reset)begin down_on<=0;lift<=0;prefix<=0;end else begin
   if(take&&rx_sof)prefix<=0;
   if(enqueue&&is_key)begin
    if(rx_data==8'he0)prefix<=1;
    else if(rx_data!=8'hf0&&!released)begin down<=rx_data;down_e0<=prefix;down_on<=1;end
    else if(released&&rx_data==down&&prefix==down_e0)down_on<=0;
   end
   if(lift!=0)begin lift<=lift-1'b1;if(lift==1)down_on<=0;end
   else if(osd_enabled&&!shown&&down_on)lift<=down_e0?2'd3:2'd2;
  end
 end
 always @(posedge clk)begin
  if(enqueue||lift!=0)queue[put]<={is_mouse&&lift==0?count[1:0]+2'd1:2'd0,lift!=0?lift_data:rx_data};
  if(!head_valid&&!fetch)head<=queue[get];
  if(reset)begin put<=0;last<=0;get<=0;released<=0;fetch<=0;head_valid<=0;end else begin
   if(take&&rx_sof)begin put<=last;released<=0;end
   if(enqueue)begin put<=next;if(rx_data==8'hf0)released<=1;end
   if(frame_end&&user&&(pointer||command==8'h05)&&admit)last<=put;
   fetch<=!head_valid&&!fetch&&get!=last;
   if(lift!=0)begin put<=put+1'b1;last<=put+1'b1;end
   if(fetch)begin head_valid<=1;get<=get+1'b1;end
   if(key_valid&&key_ready)head_valid<=0;
  end
 end
 assign key_valid=head_valid;assign key_data=head[7:0];
 assign mouse_buttons=SLOW_ENGINE?{1'b0,head[9:8]}:buttons;
 reg [10:0] osd_at=0;
 assign osd_write=payload&&channel==1&&command[7:5]==3'b001;
 assign osd_address=osd_at;assign osd_data=rx_data;
 always @(posedge clk)if(take)osd_at<=rx_sof?{rx_data[2:0],8'd0}:osd_at+1'b1;
 reg [17:0] status=0;reg button=0;reg file_ok=0,loading=0,bios_ready=0;
 // The word counter went round: the BIOS is whole and the bytes that follow
 // do not go to memory.
 reg after=0;
 assign sound_write=payload&&is_file&&loading&&after&&load_word[15:11]==0;
 assign sound_address={load_word[10:0],count[0]};assign sound_data=rx_data;
 assign floppy_writable=status[1];assign disk_writable=status[2];
 // RAM: 1, 2, 4 MiB, 512 KiB (0), and 4 MiB with the memory card (5).
 assign ram_mib={status[15:13]==2||status[15:13]==4,status[15:13]==1,status[15:13]==0||status[15:13]==4};
 assign speaker_on=!status[8];assign sound_card=status[10:9];assign sound_irq7=status[11];assign cd_fitted=!status[12];assign cpu_fast=status[3];assign ems_fitted=status[4];assign drive_volume=status[17:16];
 // Volume: High, Max, Normal are gains 1, 2, 0 of the audio mix.
 assign volume=status[6]?2'd0:status[5]?2'd2:2'd1;
 // Image size in bytes against the four the drives take; bit 0 of same: no image.
 reg [4:0] same=0;
 localparam [31:0] SIZE_720=737280,SIZE_1440=1474560,SIZE_20=41820*512,SIZE_40=83720*512;
 wire [1:0] lane=count[1:0];
 wire [4:0] equal=count[9:2]!=0?{5{rx_data==0||count[9:3]!=0}}:
  {rx_data==SIZE_40[lane*8+:8],rx_data==SIZE_20[lane*8+:8],rx_data==SIZE_1440[lane*8+:8],rx_data==SIZE_720[lane*8+:8],rx_data==0};
 wire announce=payload&&user&&command==8'h1c&&count==0;
 // may: what the microcontroller may hold. Bit 0 nothing, bit 1 a disc, bit
 // 2 a fixed disk image, bit 3 both.
 reg disc_next=0;reg [3:0] may=4'b0001;
 wire slot_1=rx_data[1:0]==2'd1;
 wire disc=CDROM!=0&&(rx_data[1:0]==2'd3||(slot_1&&(disc_next||(same[0]&&may[3]))));
 wire mount=announce&&!disc;
 // ---- Sector buffer.
 localparam [2:0] IDLE=0,CHECK=1,HOST=2,COPY_IN=3,COPY_OUT=4,BYTE=5,REPLY=6,BATTERY=7;
 reg [2:0] state=IDLE;reg disk=0,clock=0,valid=0,dirty=0,bad=0,moved=0,selected=0;reg [9:0] index=0;reg [25:0] timer=0;
 reg clock_present=0,clock_load=0,clock_dirty=0;reg [5:0] kept=0;
 wire [16:0] wanted=disk?block_lba[16:0]:clock?17'd0:{5'b0,floppy_address[20:9]};
 wire hit=valid&&unit=={clock,disk}&&lba==wanted;
 // A sector comes from the microcontroller, or goes to it, with no address: it
 // belongs to the request it was told of, however late. So a request stays
 // until its sector has moved, or its image is changed; when the time is over
 // the guest gets an error, and what comes next waits in CHECK for the buffer.
 // asked: the microcontroller has polled since the request went up. A sector
 // that comes before is that of a request whose image was changed.
 // The guest may give a request up while the card works: its controller is
 // reset, or the machine. Then nobody takes the answer, and it must not stay:
 // the fixed disk's lasts one clock, and a floppy request that has gone gets
 // none. gone: it went away; one that comes later is another, and waits.
 reg gone=0;
 reg asked=0;wire pending=host_read||host_write;
 wire served=frame_end&&user&&count[9]&&asked&&(command==8'h17&&host_read||command==8'h18&&host_write);
 // Battery bytes: address strobe, then the byte, for each; at the end the
 // address the guest had left.
 assign battery_active=state==BATTERY;
 assign battery_address=battery_active&&!battery_busy&&!moved;
 wire battery_byte=battery_active&&!battery_busy&&moved;
 assign battery_write=battery_byte&&clock_load&&!index[6];
 wire fill=payload&&user&&command==8'h17&&host_read&&asked&&!count[9];
 wire store=state==BYTE&&floppy_write&&!moved;
 wire copy=state==COPY_IN&&moved||battery_byte&&!clock_load&&!index[6];
 // One block: the sector in its first half, written and read here and read
 // by the microcontroller's clock; the menu text in the second half, 7 bits for
 // each character one after the other, the first bit in bit 8 (pcs286_sidi_spi):
 // up to 658 characters.
 wire [8:0] at=fill?count[8:0]:disk||clock?index[8:0]:floppy_address[8:0];
 wire [7:0] sector_in=fill?rx_data:disk?(index[0]?block_read_data[15:8]:block_read_data[7:0]):clock?battery_q:floppy_wdata;
 wire [7:0] q;/* verilator lint_off UNUSEDSIGNAL */ wire spare; /* verilator lint_on UNUSEDSIGNAL */
 // Quartus only merges the two uses when the block is named; any other tool
 // takes the description below.
`ifdef ALTERA_RESERVED_QIS
 altsyncram #(.operation_mode("BIDIR_DUAL_PORT"),.intended_device_family("Cyclone IV E"),.ram_block_type("M9K"),
  .width_a(9),.widthad_a(10),.numwords_a(1024),.width_b(9),.widthad_b(10),.numwords_b(1024),
  .outdata_reg_a("UNREGISTERED"),.outdata_reg_b("UNREGISTERED"),.address_reg_b("CLOCK1"),.indata_reg_b("CLOCK1"),
  .wrcontrol_wraddress_reg_b("CLOCK1"),.clock_enable_input_a("BYPASS"),.clock_enable_output_a("BYPASS"),
  .clock_enable_input_b("NORMAL"),.clock_enable_output_b("BYPASS"),.read_during_write_mode_port_a("OLD_DATA"),
  .init_file("pcs286_sidi_config.mif"),.power_up_uninitialized("FALSE")) memory(
  .clock0(clk),.address_a({1'b0,at}),.wren_a(fill||store||copy),.data_a({1'b0,sector_in}),.q_a({spare,q}),
  .clock1(sck),.clocken1(q_enable),.address_b(q_address),.wren_b(1'b0),.data_b(9'd0),.q_b(sector_q));
`else
 reg [8:0] sector[0:1023];reg [8:0] q_a,q_b;
 function automatic text_bit(input integer n);integer c;begin c=n/7;
  text_bit=c>=CONF_LEN?1'b0:CDROM!=0?CONF_CD[(CONF_LEN-1-c)*8+6-n%7]:CONF[(CONF_LEN-1-c)*8+6-n%7];end endfunction
 initial for(integer i=0;i<1024;i=i+1)for(integer j=0;j<9;j=j+1)sector[i][8-j]=i>=512&&text_bit((i-512)*9+j);
 always @(posedge clk)begin
  if(fill||store||copy)sector[{1'b0,at}]<={1'b0,sector_in};
  q_a<=sector[{1'b0,at}];
 end
 always @(posedge sck)if(q_enable)q_b<=sector[q_address];
 assign q=q_a[7:0];assign spare=q_a[8];assign sector_q=q_b;
`endif
 assign floppy_ready=state==REPLY&&!disk&&!clock&&!gone&&!floppy_rsp_valid;assign floppy_rdata=q;assign floppy_error=bad;
 assign block_ready=state==IDLE&&!floppy_valid&&!floppy_rsp_valid;
 // The reset after a change of the fixed disk image: 4,096 clocks from bit 12 on.
 // slow_tick stops with the machine.
 reg [12:0] restart=0;
 wire ready=bios_ready&&!loading&&!load_valid&&!status[0]&&!button&&!restart[12];
 assign battery_data=moved?q:index[6]?{2'b0,kept}:{2'b0,index[5:0]};
 reg [7:0] low=0;
 reg floppy_in=0,floppy_back=0;reg [16:0] empty_left=0;
 // The image of the operation under way changes. An answer already on its way
 // out is that of the old image, whole.
 wire replaced=mount&&!rx_data[1]&&state!=IDLE&&state!=REPLY&&!clock&&disk==rx_data[0];
 assign block_read_index=index[8:1];assign block_load_index=index[8:1];
 assign block_load_data={q,low};assign block_load_valid=state==COPY_OUT&&moved&&index[0];
 assign block_rsp_valid=state==REPLY&&disk;assign block_error=bad;
 always @(posedge clk)begin
  mouse_event<=0;flush<=0;
  if(reset)begin
   command<=0;channel<=0;count<=0;run<=0;failed<=0;load_valid<=0;osd_enabled<=0;status<=0;button<=0;file_ok<=0;loading<=0;bios_ready<=0;
   floppy_present<=0;disk_present<=0;host_read<=0;host_write<=0;state<=IDLE;valid<=0;dirty<=0;floppy_rsp_valid<=0;
   after<=0;sound_valid<=0;disc_next<=0;may<=4'b0001;
   clock_present<=0;clock_load<=0;clock_dirty<=0;clock<=0;floppy_back<=0;empty_left<=0;restart<=0;
  end else begin
   run<=ready&&(run||!clock_load);
   if(restart[12])restart<=restart+1'b1;
   if(overflow)failed<=1;
   if(load_valid&&load_ready)begin load_valid<=0;load_word<=load_word+1'b1;if(&load_word)after<=1;end
   if(sound_write&&count[0])begin load_word<=load_word+1'b1;if(&load_word[10:0])sound_valid<=1;end
   if(take)begin
    if(rx_sof)begin
     command<=rx_data;channel<=rx_channel;count<=0;
     if(rx_channel==1&&rx_data[7:2]==6'b010000)osd_enabled<=rx_data[0];
     if(rx_channel==2&&rx_data==8'h1d)same<=5'h1f;
    end else begin
     // At its end the count goes on between odd and even: a file comes in
     // frames of 4096 bytes, and bit 0 tells the byte of the word.
     count<=&count[9:1]?{count[9:1],!count[0]}:count+1'b1;
     // Bit 0 is the board's menu button, bit 1 its reset button.
     if(user&&command==8'h01&&count==0)button<=rx_data[1];
     if(user&&(command==8'h15||command==8'h1e)&&count==0)status[7:0]<=rx_data;
     if(user&&command==8'h1e&&count==1)status[15:8]<=rx_data;
     if(user&&command==8'h1e&&count==2)status[17:16]<=rx_data[1:0];
     if(SLOW_ENGINE==0&&user&&command==8'h04)case(count)
      0:begin buttons<=rx_data[2:0];mouse_dx[8]<=rx_data[4];mouse_dy[8]<=rx_data[5];end
      1:mouse_dx[7:0]<=rx_data;
      2:begin mouse_dy[7:0]<=rx_data;mouse_event<=1;end
      default:begin end
     endcase
     if(user&&command==8'h1d)same<=same&equal;
     if(file&&command==8'h55&&count==0)file_ok<=rx_data==0;
     if(CDROM!=0&&file&&command==8'h55&&count==0)disc_next<=rx_data[5:0]==6'd3;
     if(CDROM!=0&&announce)begin
      disc_next<=0;
      if(slot_1)begin
       if(disc_next)may<=same[0] ? {1'b0,may[3]|may[2],1'b0,may[1]|may[0]} : {may[3]|may[2],1'b0,may[1]|may[0],1'b0};
       else if(!same[0])may<={may[3]|may[1],may[2]|may[0],2'b00};
       else if(may[3:1]!=0)may<={1'b0,may[3],may[3],may[2]|may[1]};
      end
     end
     if(file&&command==8'h53&&count==0)begin
      loading<=rx_data!=0&&file_ok;load_word<=0;flush<=1;after<=0;
      if(rx_data!=0)sound_valid<=0;
      if(file_ok)bios_ready<=rx_data==0&&loading;
     end
     if(is_file&&loading)begin
      load_data<={rx_data,load_data[15:8]};load_valid<=count[0]&&!after;
     end
     // Any insertion shows an empty drive for a moment (selected).
     if(mount)begin
      if(rx_data[1])begin clock_present<=0;clock_load<=0;end
      else if(rx_data[0])begin disk_present<=0;disk_40<=same[4];end else begin if(floppy_present)empty_left<=17'(SWAP_EMPTY_TICKS);floppy_present<=0;floppy_720<=same[1];end
      selected<=1;
      if(rx_data[1:0]==1&&run&&(disk_present||same[4:3]!=0))restart<=13'h1000;
     end
    end
   end
   if(selected&&!mount)begin selected<=0;if(rx_data[1])begin clock_present<=!same[0];clock_load<=!same[0];end else if(rx_data[0])disk_present<=|same[4:3];else begin floppy_in<=|same[2:1];floppy_back<=1;end end
   if(empty_left!=0&&slow_tick)empty_left<=empty_left-1'b1;
   if(floppy_back&&empty_left==0&&!mount)begin floppy_present<=floppy_in;floppy_back<=0;end
   if(floppy_rsp_valid&&(floppy_rsp_ready||!run))floppy_rsp_valid<=0;
   if(battery_changed)clock_dirty<=1;
   if(!battery_active)kept<=battery_index;
   case(state)
    IDLE:begin
     index<=0;moved<=0;bad<=0;disk<=!floppy_valid&&block_valid;clock<=!floppy_valid&&!block_valid;
     if(battery_changed)timer<=0;else if(!timer[24])timer<=timer+1'b1;
     if(!floppy_rsp_valid&&(floppy_valid||block_valid||(clock_load?ready&&!run:clock_present&&clock_dirty&&timer[24])))begin state<=CHECK;timer<=0;end
    end
    CHECK:begin
     timer<=pending?timer+1'b1:26'd0;index<=0;moved<=0;
     if(!disk&&!clock&&(gone||!floppy_valid))state<=IDLE;
     else if(!clock&&(disk?!disk_present:!floppy_present))begin bad<=1;state<=REPLY;end
     else if(pending)begin if(&timer)begin bad<=1;failed<=1;state<=REPLY;end end
     else if(disk&&block_write&&!dirty)begin unit<=1;lba<=wanted;valid<=0;state<=COPY_IN;end
     else if(hit)state<=clock?BATTERY:disk?COPY_OUT:BYTE;
     else if(dirty)begin host_write<=1;state<=HOST;end
     else begin unit<={clock,disk};lba<=wanted;valid<=0;host_read<=1;state<=HOST;end
    end
    // The microcontroller polls, then moves the whole sector in one frame.
    HOST:begin
     timer<=timer+1'b1;
     if(served)state<=moved?REPLY:CHECK;
     else if(&timer)begin bad<=1;failed<=1;state<=REPLY;end
    end
    COPY_IN:begin
     moved<=!moved;
     if(moved)begin index<=index+1'b1;if(&index[8:0])begin host_write<=1;state<=HOST;moved<=1;end end
    end
    COPY_OUT:begin
     moved<=!moved;
     if(moved)begin low<=q;index<=index+1'b1;if(&index[8:0])state<=REPLY;end
    end
    // A changed sector goes out when its last byte is written.
    BYTE:begin
     moved<=1;
     if(!floppy_write)state<=REPLY;
     else if(!moved)dirty<=1;
     else if(&floppy_address[8:0])begin host_write<=1;state<=HOST;end
     else state<=REPLY;
    end
    BATTERY:begin
     clock_dirty<=0;
     if(!battery_busy)begin
      moved<=!moved;
      if(moved)begin
       index<=index+1'b1;
       if(index[6])begin if(clock_load)state<=REPLY;else begin host_write<=1;state<=HOST;moved<=1;end end
      end
     end
    end
    REPLY:if(clock)begin clock_load<=0;if(bad)clock_dirty<=0;state<=IDLE;end
     else if(disk)state<=IDLE;
     else begin floppy_rsp_valid<=floppy_valid&&!gone;state<=IDLE;end
    default:state<=IDLE;
   endcase
   gone<=state!=IDLE&&(gone||!floppy_valid);
   if(!pending)asked<=0;else if(take&&rx_sof&&rx_channel==2&&rx_data==8'h16)asked<=1;
   if(served)begin host_read<=0;host_write<=0;valid<=1;dirty<=0;end
   if(mount&&unit==rx_data[1:0])begin
    valid<=0;dirty<=0;host_read<=0;host_write<=0;
    // Another drive was waiting for the changed sector to go out; the battery
    // file is loaded or written again later.
    if(state==HOST)state<=clock?IDLE:CHECK;
   end
   if(replaced)begin bad<=1;state<=REPLY;end
  end
 end
endmodule
