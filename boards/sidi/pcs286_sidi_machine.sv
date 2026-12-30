// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The PCS 286 on the SiDi board: 80286 at 12 MHz, GC101 with two GC102,
// keyboard controller, DS1287, IOC02, WD37C65, ATA disk, VL16C451 and PVGA1A.
//
// Three clocks. clk is the 48 MHz system clock; the processor clock comes
// every fourth cycle, or every third with PCS286_SIDI_CPU_16. The processor
// itself is on cpu_clk, eight cycles for each of its clocks (96 or 128 MHz),
// for its shared block RAMs (macro PCS286_CPU_CLOCK_2X). video_clk is the dot
// clock the PVGA1A selects on vclk_select (25.175 or 28.322 MHz), so every
// video_clk cycle is one dot.
// Host accesses to the PVGA1A cross in pcs286_sidi_video_crossing.
//
// Everything stored outside the chips is a port: main memory and BIOS (byte
// port in clk), video memory (32-bit host port and 128-bit scan-out port in
// video_clk), the drive A sectors, the disk sectors and the battery file.
`timescale 1ns/1ps
module pcs286_sidi_machine #(
 // One microcontroller for the slow devices (pcs286_slow_devices).
 parameter SLOW_ENGINE=2,
 // An AdLib card in a slot (pcs286_sidi_adlib); audio is then the card and
 // the speaker mixed. ADLIB_COMPACT is the COMPACT of its JTOPL2.
 ADLIB=0,ADLIB_COMPACT=2,
 // A Sound Blaster Pro 2 in a slot (pcs286_sidi_sound) at 220h, DMA 1 and
 // IRQ 5 or 7 (the card's jumper); audio and audio_right are then
 // its two channels with the speaker. It answers 388h itself: the AdLib
 // card is not fitted with it. Its FM chip takes ADLIB_COMPACT.
 SOUND_BLASTER=0,
 // An ATAPI CD-ROM on a second IDE channel in a slot (pcs286_sidi_cdrom):
 // 170h-177h, 376h and IRQ 15. cd_* are the microcontroller's side of it.
 CDROM=0,
 // A 2 MB expanded memory card in a slot (palimEMS): its page registers are at
 // 260h-263h and its window at D0000h.
 EMS=0,
 // The sounds of the drives, with SOUND_BLASTER (palim_drive_sound_compact).
 DRIVE_SOUND=0)(
 input wire clk,cpu_clk,video_clk,cold_reset_n,run,
 // One cycle at 32768 Hz.
 output wire slow_tick,
`ifdef PCS286_SIDI_CPU_16
 // Changes at the edges clk and cpu_clk have in common (pcs286_sidi_clocks):
 // the processor clock is then every third cycle, 16.03 MHz.
 input wire cpu_mark,
`endif
 input wire [2:0] ram_mib,
 // Gain of the audio mix with a card: 0, 1, 2 (pcs286_sidi_audio_mix).
 input wire [1:0] volume,
 // The options of the menu. speaker_on: the speaker reaches the audio pins.
 // The cards in the slots, taken while the machine is in reset: sound_card 0
 // the Sound Blaster, 1 its FM alone at 388h as on an AdLib card, 2 none;
 // sound_irq7 its jumper (0: IRQ 5); cd_fitted the CD-ROM.
 input wire speaker_on,input wire [1:0] sound_card,input wire sound_irq7,cd_fitted,ems_fitted,
 // The sounds of the drives: 0 Normal, 1 Low, 2 High, 3 off.
 input wire [1:0] drive_volume,
 // The processor at 16 MHz instead of 12 (PCS286_SIDI_CPU_16); at any time.
 input wire cpu_fast,
 // Main memory (target 0), BIOS (target 1) and the memory of the expanded
 // memory card (target 3), one byte per request, clk.
 output wire ram_valid,input wire ram_ready,output wire ram_write,output wire [1:0] ram_target,
 output wire [23:0] ram_offset,output wire [7:0] ram_wdata,
 input wire ram_rsp_valid,output wire ram_rsp_ready,input wire ram_error,input wire [7:0] ram_rdata,
 // A word in one request: its second byte.
 output wire ram_word,output wire [7:0] ram_wdata_high,input wire [7:0] ram_rdata_high,
 // Video memory, video_clk.
 output wire vmem_valid,vmem_write,input wire vmem_ready,vmem_rsp,vmem_error,
 output wire [15:0] vmem_addr,output wire [31:0] vmem_wdata,output wire [3:0] vmem_mask,input wire [31:0] vmem_rdata,
 output wire scan_valid,scan_reserved,output wire [15:0] scan_addr,input wire scan_ready,scan_rsp,input wire [127:0] scan_data,
 input wire vmem_idle,
 // Drive A sectors as a byte stream.
 input wire floppy_present,floppy_720,floppy_writable,
 output wire floppy_valid,floppy_write,input wire floppy_ready,output wire [20:0] floppy_address,output wire [7:0] floppy_wdata,
 input wire floppy_rsp_valid,output wire floppy_rsp_ready,input wire [7:0] floppy_rdata,input wire floppy_error,
 // Fixed disk sectors.
 input wire disk_present,disk_40,disk_writable,
 output wire block_valid,input wire block_ready,output wire block_write,output wire [31:0] block_lba,
 input wire [7:0] block_read_index,output wire [15:0] block_read_data,
 input wire block_load_valid,input wire [7:0] block_load_index,input wire [15:0] block_load_data,
 input wire block_rsp_valid,output wire block_rsp_ready,input wire block_error,
 // Battery file: the bytes of the DS1287 (pcs286_sidi_ata_rtc).
 input wire battery_active,battery_address,battery_write,input wire [7:0] battery_data,
 output wire battery_busy,battery_changed,output wire [5:0] battery_index,output wire [7:0] battery_q,
 // Keyboard (set 2 bytes), mouse, serial port, speaker.
 input wire key_valid,input wire [7:0] key_data,output wire key_ready,
 input wire mouse_event,input wire [2:0] mouse_buttons,input wire [8:0] mouse_dx,mouse_dy,
 input wire [4:0] serial_in,output wire [2:0] serial_out,output wire speaker,audio,audio_right,
 // The DSP program of the Sound Blaster, a byte at a time, before run.
 input wire sound_write,input wire [11:0] sound_address,input wire [7:0] sound_data,input wire sound_valid,
 input wire cd_valid,cd_sof,input wire [7:0] cd_data,
 input wire cd_clock,cd_reset,cd_enable,cd_first,input wire [7:0] cd_byte,cd_command,input wire [10:0] cd_count,output wire cd_hold,
 // The ring of the audio of a disc (pcs286_sidi_memory).
 output wire disc_put,input wire disc_put_ready,output wire [13:0] disc_put_at,output wire [15:0] disc_put_data,
 output wire disc_take,input wire disc_take_ready,output wire [12:0] disc_take_at,input wire disc_valid,disc_right,input wire [15:0] disc_data,
 output wire [7:0] cd_reply,
 // Picture, video_clk.
 output wire [1:0] vclk_select,output wire pixel_ce,hsync,vsync,visible,border,output wire [4:0] red,blue,output wire [5:0] green,
 output wire [11:0] raster_x,output wire [10:0] raster_y,
 output wire failed);
 wire vga_src_up,vga_dst_up;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] cpu_start=0,video_start=0;
 always @(posedge clk or negedge cold_reset_n)if(!cold_reset_n)cpu_start<=0;else cpu_start<={cpu_start[1:0],1'b1};
 always @(posedge video_clk or negedge cold_reset_n)if(!cold_reset_n)video_start<=0;else video_start<={video_start[1:0],1'b1};
 wire crossing_reset_n=cpu_start[2]&&video_start[2];
 wire cold=!cpu_start[2];
 wire reset=cold||!run||!vga_src_up;
 reg [2:0] fitted=3'd1;
 reg [1:0] card_fitted=0;reg card_irq7=0,drive_fitted=1,ems_on=0;
 always @(posedge clk)if(reset)begin fitted<=ram_mib;card_fitted<=sound_card;card_irq7<=sound_irq7;drive_fitted<=cd_fitted;ems_on<=ems_fitted;end
 wire heard=speaker&&speaker_on;
 // 48 MHz: processor clock enable /4, 1 MHz service tick /48, and the
 // 1.193182 MHz and 32768 Hz enables by phase accumulation.
 reg [1:0] cpu_div=0;reg [5:0] service_div=0;reg [25:0] pit_phase=0,rtc_phase=0;
`ifdef PCS286_SIDI_CPU_16
 localparam [25:0] CLK_HZ=26'd48093750;
 // At 12 MHz three of every four processor clocks of 16 MHz pass.
 reg [1:0] skip=0;always @(posedge clk)if(cpu_div==0)skip<=skip+1'b1;
 wire cpu_ce=cpu_div==0&&(cpu_fast||skip!=0);
`else
 localparam [25:0] CLK_HZ=26'd48000000;
 wire cpu_ce=cpu_div==0;
`endif
 wire service_tick=service_div==47;
 localparam [25:0] PIT_LAST=CLK_HZ-26'd1193182,RTC_LAST=CLK_HZ-26'd32768;
 wire pit_tick=pit_phase>=PIT_LAST,rtc_tick=rtc_phase>=RTC_LAST;assign slow_tick=rtc_tick;
`ifdef PCS286_SIDI_CPU_16
 // cpu_ce is the cycle that ends at a common edge.
 reg mark_seen=0;
 always @(posedge clk)begin mark_seen<=cpu_mark;cpu_div<=cpu_mark!=mark_seen?2'd2:cpu_div==0?2'd1:2'd0;end
`else
 always @(posedge clk)cpu_div<=reset?2'd0:cpu_div+1'b1;
`endif
 always @(posedge clk)if(reset)begin service_div<=0;pit_phase<=0;rtc_phase<=0;end
  else begin service_div<=service_tick?6'd0:service_div+1'b1;
   pit_phase<=pit_tick?pit_phase-PIT_LAST:pit_phase+26'd1193182;
   rtc_phase<=rtc_tick?rtc_phase-RTC_LAST:rtc_phase+26'd32768;end
 wire pc_valid,pc_write,pc_word,pc_ready,pc_rsp_valid,pc_rsp_ready;wire [15:0] pc_port,pc_wdata,pc_rdata;wire [1:0] pc_error;
 wire io_valid,io_write,io_word,io_ready,io_rsp_valid,io_rsp_ready;wire [15:0] io_port,io_wdata,io_rdata;wire [1:0] io_error;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 wire irq14,irq8,nmi_mask,video_awake,cpu_failed;
 wire slot_valid,slot_ready,slot_rsp_valid,slot_rsp_ready;wire [15:0] slot_rdata;wire [1:0] slot_error;
 wire sound_drq,sound_dack,sound_done,sound_irq;wire [1:0] sound_type;wire [7:0] sound_out,sound_in;
 wire signed [15:0] cd_left,cd_right;
 // ---- The sounds of the drives. The heads of the fixed disk move when a
 // sector is not in the 64 of the one before it.
 wire drive_motor,drive_step;wire signed [10:0] drive_pcm;
 generate if(DRIVE_SOUND!=0)begin:drive_sound
  reg [10:0] arm=0;reg seek=0;
  always @(posedge clk)begin seek<=0;if(block_valid&&block_ready)begin arm<=block_lba[16:6];seek<=arm!=block_lba[16:6];end end
  palim_drive_sound_compact player(.clk(clk),.reset(reset),.motor(drive_motor),.floppy_step(drive_step),.hd_seek(seek),.volume(drive_volume),.sample_out(drive_pcm));
 end else begin:no_drive_sound
  assign drive_pcm=11'sd0;
 end endgenerate
 // ---- The expanded memory card. It only listens to its ports; a read of them
 // finds no device. The bytes of its window go to target 3 while the page of
 // that quarter is one of the 128 there are.
 wire io_write_taken,ems_hit;wire [23:0] bus_offset;
 generate if(EMS!=0)begin:ems
  wire [31:0] pages;
  palim_ems card(.clk(clk),.reset(reset),.enabled(ems_on),.frame_select(2'd1),.io_select(2'd0),
   .io_valid(io_write_taken),.io_ready(),.io_write(1'b1),.io_address(pc_port),.io_wdata(pc_wdata[7:0]),.io_hit(),.io_rsp_valid(),.io_rsp_ready(1'b1),.io_rdata(),
   .mem_valid(1'b0),.mem_ready(),.mem_write(1'b0),.mem_address(20'd0),.mem_wdata(8'd0),.mem_rsp_valid(),.mem_rsp_ready(1'b1),.mem_rdata(),
   .ram_valid(),.ram_ready(1'b0),.ram_write(),.ram_address(),.ram_wdata(),.ram_rsp_valid(1'b0),.ram_rsp_ready(),.ram_rdata(8'd0),.page_probe(pages));
  wire [7:0] page=pages[{backend_offset[15:14],3'b0}+:8];
  assign ems_hit=ems_on&&backend_target==2&&backend_offset[23:16]==8'h0d&&!page[7];
  assign bus_offset={backend_offset[23:21],ems_hit?page[6:0]:backend_offset[20:14],backend_offset[13:0]};
 end else begin:no_ems
  assign ems_hit=1'b0;assign bus_offset=backend_offset;
 end endgenerate
 generate if(SOUND_BLASTER!=0)begin:sound
  pcs286_sidi_sound #(.COMPACT(ADLIB_COMPACT)) card(.clk(clk),.reset(reset),.blaster(card_fitted==0),.fm(!card_fitted[1]),.io_valid(pc_valid),.io_write(pc_write),.io_port(pc_port),.io_wdata(pc_wdata),
   .io_ready(pc_ready),.io_rsp_valid(pc_rsp_valid),.io_rsp_ready(pc_rsp_ready),.io_rdata(pc_rdata),.io_error(pc_error),
   .next_valid(slot_valid),.next_ready(slot_ready),.next_rsp_valid(slot_rsp_valid),.next_rsp_ready(slot_rsp_ready),
   .next_rdata(slot_rdata),.next_error(slot_error),
   .drq(sound_drq),.dack_valid(sound_dack),.dack_type(sound_type),.dack_wdata(sound_out),.dack_done(sound_done),.dack_rdata(sound_in),.irq(sound_irq),
   .program_write(sound_write),.program_address(sound_address),.program_data(sound_data),.program_valid(sound_valid),
   .cd_left(cd_left),.cd_right(cd_right),.speaker(heard),.drives(drive_pcm),.volume(volume),.audio_left(audio),.audio_right(audio_right));
 end else begin:no_sound
  assign sound_drq=0,sound_done=0,sound_irq=0,sound_in=8'hff;
 end
 if(SOUND_BLASTER!=0)begin:no_card
 end else if(ADLIB!=0)begin:adlib
  pcs286_sidi_adlib #(.COMPACT(ADLIB_COMPACT)) card(.clk(clk),.reset(reset),.pit_tick(pit_tick),.io_valid(pc_valid),.io_write(pc_write),.io_port(pc_port),.io_wdata(pc_wdata),
   .io_ready(pc_ready),.io_rsp_valid(pc_rsp_valid),.io_rsp_ready(pc_rsp_ready),.io_rdata(pc_rdata),.io_error(pc_error),
   .next_valid(slot_valid),.next_ready(slot_ready),.next_rsp_valid(slot_rsp_valid),.next_rsp_ready(slot_rsp_ready),
   .next_rdata(slot_rdata),.next_error(slot_error),.speaker(heard),.volume(volume),.audio(audio));
  assign audio_right=audio;
 end else begin:no_adlib
  assign slot_valid=pc_valid,pc_ready=slot_ready,pc_rsp_valid=slot_rsp_valid,slot_rsp_ready=pc_rsp_ready;
  assign pc_rdata=slot_rdata,pc_error=slot_error,audio=heard,audio_right=heard;
 end endgenerate
 wire board_valid,board_ready,board_rsp_valid,board_rsp_ready,irq15;wire [15:0] board_rdata;wire [1:0] board_error;
`ifdef PCS286_SIDI_CPU_16
 localparam integer CD_CLOCKS=1090,CD_SIXTEENTHS=9;
`else
 localparam integer CD_CLOCKS=1088,CD_SIXTEENTHS=7;
`endif
 generate if(CDROM!=0)begin:cdrom
  wire cd_audio,cd_room;
  pcs286_sidi_cdda #(.CLOCKS(CD_CLOCKS),.SIXTEENTHS(CD_SIXTEENTHS)) disc(.clk(clk),.enable(cd_audio),.fw_valid(cd_valid),.fw_sof(cd_sof),.fw_data(cd_data),.hold(cd_hold),.room(cd_room),
   .put_valid(disc_put),.put_ready(disc_put_ready),.put_at(disc_put_at),.put_data(disc_put_data),
   .take_request(disc_take),.take_ready(disc_take_ready),.take_at(disc_take_at),.take_valid(disc_valid),.take_right(disc_right),.take_data(disc_data),
   .left(cd_left),.right(cd_right));
  pcs286_sidi_cdrom card(.clk(clk),.power_on(cold),.reset(reset),.fitted(drive_fitted),.io_valid(slot_valid),.io_write(pc_write),.io_port(pc_port),.io_wdata(pc_wdata),
   .io_ready(slot_ready),.io_rsp_valid(slot_rsp_valid),.io_rsp_ready(slot_rsp_ready),.io_rdata(slot_rdata),.io_error(slot_error),
   .next_valid(board_valid),.next_ready(board_ready),.next_rsp_valid(board_rsp_valid),.next_rsp_ready(board_rsp_ready),
   .next_rdata(board_rdata),.next_error(board_error),.irq(irq15),
   .fw_valid(cd_valid),.fw_sof(cd_sof),.fw_data(cd_data),.sck(cd_clock),.sck_reset(cd_reset),.sck_enable(cd_enable),.sck_first(cd_first),
   .sck_byte(cd_byte),.sck_command(cd_command),.sck_count(cd_count),.sck_reply(cd_reply),.audio(cd_audio),.audio_room(cd_room));
 end else begin:no_cdrom
  assign board_valid=slot_valid,slot_ready=board_ready,slot_rsp_valid=board_rsp_valid,board_rsp_ready=slot_rsp_ready;
  assign slot_rdata=board_rdata,slot_error=board_error,irq15=0,cd_reply=8'd0,cd_hold=1'b0,cd_left=16'sd0,cd_right=16'sd0;
  assign disc_put=1'b0,disc_put_at=14'd0,disc_put_data=16'd0,disc_take=1'b0,disc_take_at=13'd0;
 end endgenerate
 pcs286_sidi_ata_rtc ata_rtc(.clk(clk),.reset(cold),.board_reset(reset),.rtc_tick(rtc_tick),
  .io_valid(board_valid),.io_write(pc_write),.io_word(pc_word),.io_port(pc_port),.io_wdata(pc_wdata),
  .io_ready(board_ready),.io_rsp_valid(board_rsp_valid),.io_rsp_ready(board_rsp_ready),.io_rdata(board_rdata),.io_error(board_error),
  .video_valid(io_valid),.video_write(io_write),.video_word(io_word),.video_port(io_port),.video_wdata(io_wdata),
  .video_ready(io_ready),.video_rsp_valid(io_rsp_valid),.video_rsp_ready(io_rsp_ready),.video_rdata(io_rdata),.video_error(io_error),
  .battery_active(battery_active),.battery_address(battery_address),.battery_write(battery_write),.battery_data(battery_data),
  .battery_busy(battery_busy),.battery_changed(battery_changed),.battery_index(battery_index),.battery_q(battery_q),
  .irq8(irq8),.nmi_mask(nmi_mask),
  .irq14(irq14),.media_present(disk_present),.model_40(disk_40),.media_writable(disk_writable),
  .block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),
  .block_load_index(block_load_index),.block_load_data(block_load_data),.block_rsp_valid(block_rsp_valid),
  .block_rsp_ready(block_rsp_ready),.block_error(block_error));
 pcs286_system #(.MOUSE_ENABLE(1),.SLOW_ENGINE(SLOW_ENGINE),.COMPACT_CPU(2),.KEYBOARD_COMPACT(1),.DEVICES_COMPACT(1),.BRIDGE_COMPACT(3),.IO_WAIT_STATES(0),.RUNTIME_RAM(1),.BUS_EARLY_READY(1),.GUEST_SAFE(1),.KEYBOARD_REPLY_PRIORITY(1),
  .KBC_INDEPENDENT_INPUT(1),.PIC_OPTIONAL_ICW4(1),.KBC_83_COMPAT(1),.MODE(3),.VIDEO_ENABLE(1),.IO_HOLES_FF(1),
  .FDC_ENABLE(1),.FDC_DRIVE_A(1),.EXTERNAL_ATA_ENABLE(1),.EXTERNAL_RTC_ENABLE(1),.EXTERNAL_ADLIB_ENABLE(ADLIB!=0&&SOUND_BLASTER==0),.EXTERNAL_AUDIO_ENABLE((SOUND_BLASTER!=0) ? 2 : 0),.EXTERNAL_CDROM_ENABLE((CDROM!=0) ? 1 : 0)) system(
  .diagnostic(),.cpu_stop_debug(),.cpu_debug(),.bus_debug(),
  .clk(clk),.cpu_clk(cpu_clk),
`ifdef PCS286_SIDI_CPU_16
  .cpu_mark(cpu_mark),.start_in_ts(cpu_fast),
`endif
  .reset(reset),.cpu_ce(cpu_ce),.service_tick(service_tick),.pit_tick(pit_tick),.rtc_tick(rtc_tick),.ram_mib(fitted),
  .external_irq({irq15,irq14,5'b0,irq8,sound_irq&&card_irq7,1'b0,sound_irq&&!card_irq7,5'b0}),.drq1(sound_drq),.dack1_valid(sound_dack),.dack1_type(sound_type),.dack1_wdata(sound_out),.dack1_done(sound_done),.dack1_rdata(sound_in),
  .drive_motor(drive_motor),.drive_step(drive_step),.io_write_taken(io_write_taken),.pc_speaker(speaker),.external_nmi(1'b0),.external_rtc_nmi_mask(nmi_mask),.external_rtc_calendar_error(1'b0),
  .vga_io_valid(pc_valid),.vga_io_write(pc_write),.vga_io_word(pc_word),.vga_io_port(pc_port),.vga_io_wdata(pc_wdata),
  .vga_io_ready(pc_ready),.vga_io_rsp_valid(pc_rsp_valid),.vga_io_rsp_ready(pc_rsp_ready),.vga_io_rdata(pc_rdata),.vga_io_error(pc_error),
  .key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),
  .mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),
  .dev_valid(1'b0),.dev_ready(),.dev_channel(3'd0),.dev_to_memory(1'b0),.dev_wdata(16'h0000),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),
  .backend_valid(backend_valid),.backend_ready(backend_ready),.backend_write(backend_write),.backend_target(backend_target),
  .backend_offset(backend_offset),.backend_wdata(backend_wdata),.backend_rsp_valid(backend_rsp_valid),.backend_rsp_ready(backend_rsp_ready),
  .backend_error(backend_error),.backend_rdata(backend_rdata),
  .backend_word(ram_word),.backend_wdata_high(ram_wdata_high),.backend_rdata_high(ram_rdata_high),
  .cpu_halted(),.cpu_failed(cpu_failed),.cpu_ip(),.a20_enabled(),.nmi_masked(),.rtc_calendar_error(),.video_awake(video_awake),
  .cpu_reset_count(),.refresh_granted(),.refresh_detect(),
  .fdc_media_present(floppy_present),.fdc_media_720(floppy_720),.fdc_media_valid(floppy_valid),.fdc_media_ready(floppy_ready),
  .fdc_media_address(floppy_address),.fdc_media_rsp_valid(floppy_rsp_valid),.fdc_media_rsp_ready(floppy_rsp_ready),
  .fdc_media_rdata(floppy_rdata),.fdc_media_error(floppy_error),.fdc_media_writable(floppy_writable),
  .fdc_media_write(floppy_write),.fdc_media_wdata(floppy_wdata),.serial_in(serial_in),.serial_out(serial_out));
 wire h_valid,h_io,h_write,h_ready,h_rsp,h_error;wire [19:0] h_addr;wire [7:0] h_data;wire [15:0] h_reply;
 // The memory goes on through a reset of the machine: the answer to a cycle that
 // the reset cut is taken here, or the memory would keep it and take no other.
 wire bus_rsp_ready;assign ram_rsp_ready=bus_rsp_ready||reset;
 pcs286_video_bus #(.POST_WRITES(1)) owner(.clk(clk),.reset(reset),.video_awake(video_awake),
  .io_valid(io_valid),.io_write(io_write),.io_word(io_word),.io_port(io_port),.io_wdata(io_wdata),.io_ready(io_ready),
  .io_rsp_valid(io_rsp_valid),.io_rsp_ready(io_rsp_ready),.io_rdata(io_rdata),.io_error(io_error),
  .backend_valid(backend_valid),.backend_ready(backend_ready),.backend_write(backend_write),.backend_target(backend_target|{1'b0,ems_hit}),
  .backend_offset(bus_offset),.backend_wdata(backend_wdata),.backend_rsp_valid(backend_rsp_valid),.backend_rsp_ready(backend_rsp_ready),
  .backend_error(backend_error),.backend_rdata(backend_rdata),
  .ram_valid(ram_valid),.ram_ready(ram_ready),.ram_write(ram_write),.ram_target(ram_target),.ram_offset(ram_offset),.ram_wdata(ram_wdata),
  .ram_rsp_valid(ram_rsp_valid),.ram_rsp_ready(bus_rsp_ready),.ram_error(ram_error),.ram_rdata(ram_rdata),
  .req_valid(h_valid),.req_io(h_io),.req_write(h_write),.req_addr(h_addr),.req_data(h_data),
  .req_ready(h_ready),.rsp_valid(h_rsp),.rsp_error(h_error),.rsp_data(h_reply[7:0]),.idle());
 wire req_valid,req_io,req_write,req_ready,rsp_valid,rsp_error;wire [19:0] req_addr;wire [15:0] req_word;wire [7:0] rsp_data;
 pcs286_sidi_video_crossing #(.POST_WRITES(1)) vga_crossing(.reset_n(crossing_reset_n),.src_clk(clk),.dst_clk(video_clk),
  .s_req_valid(h_valid),.s_req_io(h_io),.s_req_write(h_write),.s_req_addr(h_addr),.s_req_data(h_data),
  .s_req_ready(h_ready),.s_rsp_valid(h_rsp),.s_rsp_error(h_error),.s_rsp_data(h_reply[7:0]),
  .m_req_valid(req_valid),.m_req_io(req_io),.m_req_write(req_write),.m_req_addr(req_addr),.m_req_data(req_word[7:0]),
  .m_req_ready(req_ready),.m_rsp_valid(rsp_valid),.m_rsp_error(rsp_error),.m_rsp_data(rsp_data),.src_up(vga_src_up),.dst_up(vga_dst_up));
 wire video_fault;
 pcs286_sidi_video video(.clk(video_clk),.reset_n(video_start[2]&&vga_dst_up),.bridge_idle(vmem_idle),
  .req_valid(req_valid),.req_io(req_io),.req_write(req_write),.req_addr(req_addr),.req_data(req_word[7:0]),
  .req_ready(req_ready),.rsp_valid(rsp_valid),.rsp_error(rsp_error),.rsp_data(rsp_data),
  .backend_valid(vmem_valid),.backend_write(vmem_write),.backend_ready(vmem_ready),.backend_rsp(vmem_rsp),.backend_error(vmem_error),
  .backend_addr(vmem_addr),.backend_wdata(vmem_wdata),.backend_mask(vmem_mask),.backend_rdata(vmem_rdata),
  .video_valid(scan_valid),.video_reserved(scan_reserved),.video_addr(scan_addr),.video_ready(scan_ready),.video_rsp(scan_rsp),.video_data(scan_data),
  .raster_x(raster_x),.raster_y(raster_y),.visible(visible),.border(border),.fault(video_fault),.hsync(hsync),.vsync(vsync),.pixel_ce(pixel_ce),
  .red(red),.green(green),.blue(blue),.vclk_select(vclk_select));
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] fault_sync=0;
 always @(posedge clk)fault_sync<={fault_sync[0],video_fault};
 assign failed=cpu_failed||fault_sync[1];
endmodule
