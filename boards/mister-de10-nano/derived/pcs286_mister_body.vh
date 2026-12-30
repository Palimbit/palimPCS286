// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Shared body extracted from the owned
// EP55 CPU/video composition. The optional GPL3+ SD composition retains its
// own notices; original clocks/CDC/loader/video paths are common to both tops.
 localparam integer SD_SERVICE=1;
 wire cmos_boot_done,cmos_irq8,cmos_nmi_mask,cmos_calendar_error,cmos_save_error;
 // Clocks are supplied by the MiSTer Cyclone V platform.
 wire locks=cpu_locked&&video_locked&&host_reset_n;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] cpu_start=0,video_start=0;
 always @(posedge clk or negedge locks)if(!locks)cpu_start<=0;else cpu_start<={cpu_start[1:0],1'b1};
 always @(posedge video_clk or negedge locks)if(!locks)video_start<=0;else video_start<={video_start[1:0],1'b1};
 wire cold_reset_n=video_start[2];wire crossing_reset_n=cpu_start[2]&&video_start[2];
 wire initialized,boot_done,boot_failed;wire [31:0] refresh_count;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] boot_sync=0;
 always @(posedge clk)if(!cpu_start[2])boot_sync<=0;else boot_sync<={boot_sync[1:0],boot_done};
 wire ram_src_up,ram_dst_up,vga_src_up,vga_dst_up;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] ram_meta=0,ram_sync=0;
 reg [2:0] ram_mib=3'd1;
 // Cards of the menu, taken in reset like the memory.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [3:0] cards_meta=0,cards_sync=0;
 reg [1:0] card_fitted=0;reg card_irq7=0,ems_on=0;
 wire reset=!cmos_boot_done||!cpu_start[2]||!boot_sync[2]||!ram_src_up||!vga_src_up;
 always @(posedge clk)begin
  ram_meta<=ram_setting;ram_sync<=ram_meta;
  cards_meta<={ems_enable,sound_irq7,sound_card};cards_sync<=cards_meta;
  // 1, 2 and 4 MB, 512 KB, and 4 MB on the board with a memory card up to 16.
  if(reset)begin
   ram_mib<=(ram_sync==3'd1) ? 3'd2 : (ram_sync==3'd2) ? 3'd4 : (ram_sync==3'd3) ? 3'd0 : (ram_sync==3'd4) ? 3'd5 : 3'd1;
   {ems_on,card_irq7,card_fitted}<=cards_sync;
  end
 end
 reg [1:0] cpu_div=0;reg [5:0] service_div=0;reg [25:0] pit_phase=0,rtc_phase=0;
 wire cpu_ce=cpu_div==0,service_tick=service_div==47;
 wire pit_tick=pit_phase>=26'd46806818,rtc_tick=rtc_phase>=26'd47967232;
 always @(posedge clk)if(reset)begin cpu_div<=0;service_div<=0;pit_phase<=0;rtc_phase<=0;end
  else begin cpu_div<=cpu_div+1'b1;service_div<=service_tick?0:service_div+1'b1;
   pit_phase<=pit_tick?pit_phase-26'd46806818:pit_phase+26'd1193182;
   rtc_phase<=rtc_tick?rtc_phase-26'd47967232:rtc_phase+26'd32768;end
 wire io_valid,io_write,io_word,io_ready,io_rsp_valid,io_rsp_ready;wire [15:0] io_port,io_wdata,io_rdata;wire [1:0] io_error;
 wire backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error;
 wire [1:0] backend_target;wire [23:0] backend_offset;wire [7:0] backend_wdata,backend_rdata;
 // Word requests (BRIDGE_COMPACT 3) are not used.
 wire backend_word;wire [7:0] backend_wdata_high,backend_rdata_high=8'h00; wire drive_motor,drive_step,io_write_taken;
 wire cpu_halted,cpu_failed,rtc_calendar_error;wire [15:0] cpu_ip;
 // Raw Set2 event input is supplied by hps_io in the CPU clock.
 // IO_HOLES_FF: a port no board device decodes reads FFh and ignores writes
 // (docs/io-decode-integration.md); errors of decoded devices still propagate.
 wire [127:0] diagnostic;
 wire[127:0]cpu_stop_debug;wire [319:0] cpu_debug,video_debug;wire [127:0]bus_debug;
 // The video probe carries the chip's scan setup (palimPVGA1A scan_config).
 wire [79:0] video_scan;wire [1:0] video_clock_select;wire video_clock_divided;
 wire fdc_media_present,fdc_media_720,fdc_media_valid,fdc_media_ready,fdc_media_rsp_valid,fdc_media_rsp_ready,fdc_media_error;
 wire [20:0] fdc_media_address;wire [7:0] fdc_media_rdata;
 // Drive A is read only on this board.
 wire fdc_media_writable,fdc_media_write;wire [7:0] fdc_media_wdata;
 wire floppy_image_writable;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] floppy_enable_sync=0;
 always @(posedge clk)floppy_enable_sync<={floppy_enable_sync[0],floppy_write_enable};
 assign fdc_media_writable=floppy_image_writable&&floppy_enable_sync[1];
 wire sd_service_ready,sd_quarantined,sd_pending;wire [31:0] sd_rejected;
`ifdef PCS286_HDD
 localparam integer EXTERNAL_ATA=1;
 wire hdd_present,hdd_40,hdd_writable,ata_irq14;
 wire uio_start,uio_stop,uio_abort,uio_valid;wire [7:0] uio_rx,cmos_tx;
 wire block_valid,block_ready,block_write,block_rsp_valid,block_rsp_ready,block_error,block_load_valid;
 wire [31:0] block_lba;wire [7:0] block_read_index,block_load_index;wire [15:0] block_read_data,block_load_data;
`else
 localparam integer EXTERNAL_ATA=0;
 wire ata_irq14=1'b0;
 assign cmos_boot_done=1;assign cmos_irq8=0;assign cmos_nmi_mask=1;assign cmos_calendar_error=0;assign cmos_save_error=0;
`endif
 assign uio_abort=0;
 wire nv_mount_valid,nv_mount_present,nv_mount_writable;
 wire [31:0] nv_mount_epoch,nv_req_epoch;
 wire nv_req_valid,nv_req_write,nv_req_slot,nv_req_ready,nv_write_valid,nv_write_ready;
 wire nv_rsp_valid,nv_rsp_ready;
 wire [3:0] nv_rsp_error;
 wire [8:0] nv_write_index,nv_read_addr;
 wire [7:0] nv_write_data,nv_read_data;
 pcs286_mister_cmos #(.MOUNT_WAIT(CMOS_MOUNT_WAIT)) cmos_storage(.clk(clk),.reset(!cpu_start[2]),.boot_done(cmos_boot_done),
  .host_time_valid(host_time_valid),.host_time(host_time),.host_time_busy(host_time_busy),
  .mount_valid(nv_mount_valid),.mount_present(nv_mount_present),.mount_writable(nv_mount_writable),.mount_epoch(nv_mount_epoch),
  .req_valid(nv_req_valid),.req_write(nv_req_write),.req_slot(nv_req_slot),.req_epoch(nv_req_epoch),.req_ready(nv_req_ready),
  .write_valid(nv_write_valid),.write_index(nv_write_index),.write_data(nv_write_data),.write_ready(nv_write_ready),
  .rsp_valid(nv_rsp_valid),.rsp_error(nv_rsp_error),.rsp_ready(nv_rsp_ready),.read_addr(nv_read_addr),.read_data(nv_read_data),
  .uio_start(uio_start),.uio_stop(uio_stop),.uio_valid(uio_valid),.uio_rx(uio_rx),.uio_tx(cmos_tx));
 assign sd_service_ready=cpu_locked;assign sd_rejected=0;
 // 3 s at 48 MHz.
 pcs286_mister_media #(.SWAP_EMPTY_CLOCKS(144_000_000)) endpoint(.clk(clk),.service_clk(video_clk),.reset_n(cpu_locked&&video_locked),.client_up(cpu_start[2]),
  .allow_writes(allow_writes),.img_readonly(img_readonly),.img_mounted(img_mounted),.img_size(img_size),
  .sd_rd(sd_rd),.sd_wr(sd_wr),.sd_ack(sd_ack),.sd_buff_din(sd_buff_din),.sd_lba(sd_lba),
  .sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),.sd_buff_wr(sd_buff_wr),
  .fault(sd_quarantined),.service_pending(sd_pending),
  .media_present(fdc_media_present),.media_720(fdc_media_720),.media_valid(fdc_media_valid),.media_ready(fdc_media_ready),
  .media_address(fdc_media_address),.media_rsp_valid(fdc_media_rsp_valid),.media_rsp_ready(fdc_media_rsp_ready),
  .media_rdata(fdc_media_rdata),.media_error(fdc_media_error),
  .media_write(fdc_media_write),.media_wdata(fdc_media_wdata),.media_writable(floppy_image_writable),
  .hdd_present(hdd_present),.hdd_40(hdd_40),.hdd_writable(hdd_writable),.*);
 wire pc_io_valid,pc_io_write,pc_io_word,pc_io_ready,pc_io_rsp_valid,pc_io_rsp_ready;
 wire [15:0] pc_io_port,pc_io_wdata,pc_io_rdata;wire [1:0] pc_io_error;
 wire slot_valid,slot_write,slot_word,slot_ready,slot_rsp_valid,slot_rsp_ready;
 wire [15:0] slot_port,slot_wdata,slot_rdata;wire [1:0] slot_error;
 // What the sound card leaves goes on to the disk interface, the CD-ROM card
 // and the video.
 wire card_next_valid,card_next_ready,card_next_rsp_valid,card_next_rsp_ready;wire [15:0] card_next_rdata;wire [1:0] card_next_error;
 // ---- The expanded memory card. It only listens to its ports; a read of them
 // finds no device. The bytes of its window go to target 3 while the page of
 // that quarter is one of the 128 there are.
 wire [31:0] ems_pages;
 palim_ems ems(.clk(clk),.reset(reset),.enabled(ems_on),.frame_select(2'd1),.io_select(2'd0),
  .io_valid(io_write_taken),.io_ready(),.io_write(1'b1),.io_address(pc_io_port),.io_wdata(pc_io_wdata[7:0]),.io_hit(),.io_rsp_valid(),.io_rsp_ready(1'b1),.io_rdata(),
  .mem_valid(1'b0),.mem_ready(),.mem_write(1'b0),.mem_address(20'd0),.mem_wdata(8'd0),.mem_rsp_valid(),.mem_rsp_ready(1'b1),.mem_rdata(),
  .ram_valid(),.ram_ready(1'b0),.ram_write(),.ram_address(),.ram_wdata(),.ram_rsp_valid(1'b0),.ram_rsp_ready(),.ram_rdata(8'd0),.page_probe(ems_pages));
 wire [7:0] ems_page=ems_pages[{backend_offset[15:14],3'b0}+:8];
 wire ems_hit=ems_on&&backend_target==2&&backend_offset[23:16]==8'h0d&&!ems_page[7];
 wire [23:0] bus_offset={backend_offset[23:21],ems_hit?ems_page[6:0]:backend_offset[20:14],backend_offset[13:0]};
`ifdef PCS286_HDD
 pcs286_ata_io #(.CMOS_ENABLE(1),.GUEST_SAFE(1)) ata_io(.rtc_tick(rtc_tick),.uio_start(uio_start),.uio_stop(uio_stop),.uio_abort(uio_abort),.uio_valid(uio_valid),.uio_rx(uio_rx),.cmos_tx(cmos_tx),.cmos_boot_done(cmos_boot_done),.cmos_irq8(cmos_irq8),.cmos_nmi_mask(cmos_nmi_mask),.cmos_calendar_error(cmos_calendar_error),.cmos_save_error(cmos_save_error),.clk(clk),.reset(!cpu_start[2]),
  .io_valid(card_next_valid),.io_write(pc_io_write),.io_word(pc_io_word),.io_port(pc_io_port),.io_wdata(pc_io_wdata),
  .io_ready(card_next_ready),.io_rsp_valid(card_next_rsp_valid),.io_rsp_ready(card_next_rsp_ready),.io_rdata(card_next_rdata),.io_error(card_next_error),
  .video_valid(slot_valid),.video_write(slot_write),.video_word(slot_word),.video_port(slot_port),.video_wdata(slot_wdata),
  .video_ready(slot_ready),.video_rsp_valid(slot_rsp_valid),.video_rsp_ready(slot_rsp_ready),.video_rdata(slot_rdata),.video_error(slot_error),
  .irq14(ata_irq14),.media_present(hdd_present),.model_40(hdd_40),.media_writable(hdd_writable),
  .block_valid(block_valid),.block_ready(block_ready),.block_write(block_write),.block_lba(block_lba),
  .block_read_index(block_read_index),.block_read_data(block_read_data),.block_load_valid(block_load_valid),
  .block_load_index(block_load_index),.block_load_data(block_load_data),.block_rsp_valid(block_rsp_valid),
  .block_rsp_ready(block_rsp_ready),.block_error(block_error));
`else
 assign slot_valid=card_next_valid;assign slot_write=pc_io_write;assign slot_word=pc_io_word;assign slot_port=pc_io_port;assign slot_wdata=pc_io_wdata;
 assign card_next_ready=slot_ready;assign card_next_rsp_valid=slot_rsp_valid;assign slot_rsp_ready=card_next_rsp_ready;assign card_next_rdata=slot_rdata;assign card_next_error=slot_error;
`endif
 // The CD-ROM card between those devices and the rest of the I/O channel.
 wire cd_irq15,cd_valid;wire signed [15:0] cd_left,cd_right;
 generate if(CDROM_ENABLE)begin:cdrom
  // The menu's choice: taken while the machine is in reset, as ram_mib.
  (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] enable_sync=0;
  reg present=0;
  always @(posedge clk)begin enable_sync<={enable_sync[0],cd_enable};if(reset)present<=enable_sync[1];end
  pcs286_mister_cdrom card(.clk(clk),.reset(reset),.present(present),
   .io_valid(slot_valid),.io_write(slot_write),.io_word(slot_word),.io_port(slot_port),.io_wdata(slot_wdata),
   .io_ready(slot_ready),.io_rsp_valid(slot_rsp_valid),.io_rsp_ready(slot_rsp_ready),.io_rdata(slot_rdata),.io_error(slot_error),
   .next_valid(io_valid),.next_write(io_write),.next_word(io_word),.next_port(io_port),.next_wdata(io_wdata),
   .next_ready(io_ready),.next_rsp_valid(io_rsp_valid),.next_rsp_ready(io_rsp_ready),.next_rdata(io_rdata),.next_error(io_error),
   .irq15(cd_irq15),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),
   .service_clk(video_clk),.img_mounted(cd_img_mounted),.img_size(img_size),.sd_lba(cd_sd_lba),.sd_blk_cnt(cd_sd_blk_cnt),.sd_rd(cd_sd_rd),
   .sd_ack(cd_sd_ack),.sd_buff_dout(sd_buff_dout),.sd_buff_wr(cd_buff_wr));
 end else begin:no_cdrom
  assign io_valid=slot_valid;assign io_write=slot_write;assign io_word=slot_word;assign io_port=slot_port;assign io_wdata=slot_wdata;
  assign slot_ready=io_ready;assign slot_rsp_valid=io_rsp_valid;assign io_rsp_ready=slot_rsp_ready;assign slot_rdata=io_rdata;assign slot_error=io_error;
  assign cd_irq15=0;assign cd_valid=0;assign cd_left=0;assign cd_right=0;assign cd_sd_rd=0;assign cd_sd_lba=0;assign cd_sd_blk_cnt=0;
 end endgenerate
 wire video_awake; // PVGA1A awake (102h bit 0)
 pcs286_system #(.MOUSE_ENABLE(1),.COMPACT_CPU(COMPACT_CPU),.RUNTIME_RAM(1),.BUS_EARLY_READY(1),.GUEST_SAFE(1),.KEYBOARD_REPLY_PRIORITY(1),.EXTERNAL_AUDIO_ENABLE(AUDIO_ENABLE ? 2 : 0),.DRIVE_EVENTS(AUDIO_ENABLE),.KBC_INDEPENDENT_INPUT(1),.PIC_OPTIONAL_ICW4(1),.KBC_83_COMPAT(1),.MODE(MODE),.VIDEO_ENABLE(1),.IO_HOLES_FF(1),.FDC_ENABLE(1),.FDC_DRIVE_A(SD_SERVICE),.EXTERNAL_ATA_ENABLE(EXTERNAL_ATA),.EXTERNAL_RTC_ENABLE(EXTERNAL_ATA),.EXTERNAL_CDROM_ENABLE(CDROM_ENABLE),.DIAG_RESET(DIAG_RESET),.NPX_PRESENT(NPX_PRESENT)) system(.serial_in(serial_in),.serial_out(serial_out),.ram_mib(ram_mib),.drq1(audio_drq1),.dack1_valid(audio_dack1),.dack1_type(audio_dack1_type),.dack1_wdata(audio_dack1_wdata),.dack1_done(audio_dack1_done),.dack1_rdata(audio_dack1_rdata),.pc_speaker(pc_speaker),.external_rtc_nmi_mask(cmos_nmi_mask),.external_rtc_calendar_error(cmos_calendar_error),
  .cpu_stop_debug(cpu_stop_debug),.bus_debug(bus_debug),.cpu_debug(cpu_debug),.diagnostic(diagnostic),.fdc_media_720(fdc_media_720),.external_irq({cd_irq15,ata_irq14,5'b0,cmos_irq8,audio_irq&&card_irq7,1'b0,audio_irq&&!card_irq7,5'b0}),.external_nmi(1'b0),
  .vga_io_valid(pc_io_valid),.vga_io_write(pc_io_write),.vga_io_word(pc_io_word),.vga_io_port(pc_io_port),.vga_io_wdata(pc_io_wdata),
  .vga_io_ready(pc_io_ready),.vga_io_rsp_valid(pc_io_rsp_valid),.vga_io_rsp_ready(pc_io_rsp_ready),.vga_io_rdata(pc_io_rdata),.vga_io_error(pc_io_error),
  .key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),
  .mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),.dev_valid(1'b0),.dev_ready(),.dev_channel(3'd0),.dev_to_memory(1'b0),.dev_wdata(16'h0000),
  .dev_rsp_valid(),.dev_rsp_ready(1'b1),.dev_rdata(),.dev_error(),.dev_tc(),.a20_enabled(),.nmi_masked(),
  .cpu_reset_count(),.refresh_granted(),.refresh_detect(),.*);
 wire ram_valid,ram_ready,ram_write,ram_rsp_valid,ram_rsp_ready,ram_error;wire [1:0] ram_target;
 wire [23:0] ram_offset;wire [7:0] ram_wdata,ram_rdata;
 wire h_valid,h_io,h_write,h_ready,h_rsp,h_error;wire [19:0] h_addr;wire [7:0] h_data;wire [15:0] h_reply;
 pcs286_video_bus owner(.req_valid(h_valid),.req_io(h_io),.req_write(h_write),.req_addr(h_addr),.req_data(h_data),
  .req_ready(h_ready),.rsp_valid(h_rsp),.rsp_error(h_error),.rsp_data(h_reply[7:0]),.idle(),
  .backend_target(backend_target|{1'b0,ems_hit}),.backend_offset(bus_offset),.*);
 wire req_valid,req_io,req_write,req_ready,rsp_valid,rsp_error;wire [19:0] req_addr;wire [15:0] m_data;wire [7:0] req_data=m_data[7:0],rsp_data;
 pcs86_bios_transaction_cdc vga_crossing(.reset_n(crossing_reset_n),.src_clk(clk),.dst_clk(video_clk),
  .s_req_valid(h_valid),.s_req_io(h_io),.s_req_write(h_write),.s_req_inta(1'b0),.s_req_addr(h_addr),.s_req_data({8'b0,h_data}),.s_req_be(2'b01),
  .s_req_ready(h_ready),.s_rsp_valid(h_rsp),.s_rsp_error(h_error),.s_rsp_data(h_reply),
  .m_req_valid(req_valid),.m_req_io(req_io),.m_req_write(req_write),.m_req_inta(),.m_req_addr(req_addr),.m_req_data(m_data),.m_req_be(),
  .m_req_ready(req_ready),.m_rsp_valid(rsp_valid),.m_rsp_error(rsp_error),.m_rsp_data({8'b0,rsp_data}),.src_up(vga_src_up),.dst_up(vga_dst_up));
 wire mr,mready,mw,mrsp,merror;wire [1:0] mt;wire [23:0] ma;wire [7:0] md,mrd;
 wire [127:0] mline;
 pcs286_mister_ram_front ram_crossing(.m_line(mline),.reset_n(crossing_reset_n),.src_clk(clk),.dst_clk(mem_clk),
  .req_valid(ram_valid),.req_ready(ram_ready),.req_write(ram_write),.req_target(ram_target),.req_offset(ram_offset),.req_data(ram_wdata),
  .rsp_valid(ram_rsp_valid),.rsp_ready(ram_rsp_ready),.rsp_error(ram_error),.rsp_data(ram_rdata),
  .m_valid(mr),.m_ready(mready),.m_write(mw),.m_target(mt),.m_offset(ma),.m_data(md),.m_rsp(mrsp),.m_error(merror),.m_rdata(mrd),.src_up(ram_src_up),.dst_up(ram_dst_up));
 wire vmem_valid,vmem_write,vmem_ready,vmem_rsp,vmem_error;wire [15:0] vmem_addr;wire [31:0] vmem_wdata,vmem_rdata;wire [3:0] vmem_mask;
 wire video_valid,video_reserved,video_ready,video_rsp,bridge_idle;wire [15:0] video_addr;wire [127:0] video_data;
 wire [11:0] raster_x;wire [10:0] raster_y;wire raster_visible,configured,fault,pixel_ce_out,raster_border;
 wire hs,vs;wire [4:0] r,b;wire [5:0] g;
 // Video probe: scan_config, the divided dot clock and the vertical sync,
 // active high.
 assign video_debug={238'b0,vs,video_clock_divided,video_scan};
 wire video_reset_n=cold_reset_n&&boot_done&&vga_dst_up;
 wire pc_speaker,audio_irq;
 // The card's DMA channel 1 on the I/O channel: DRQ1 and the DACK1 cycles.
 wire audio_drq1,audio_dack1,audio_dack1_done;wire [1:0] audio_dack1_type;wire [7:0] audio_dack1_wdata,audio_dack1_rdata;
 wire audio_next,audio_next_ready,audio_next_rsp,audio_next_error;wire [7:0] audio_next_data;
 // Every port access and video memory cycle that comes this far is the video's.
 assign audio_next=req_valid;assign req_ready=audio_next_ready;assign rsp_valid=audio_next_rsp;assign rsp_error=audio_next_error;
 generate if(AUDIO_ENABLE)begin:audio
  // The sounds of the drives. The heads of the fixed disk move when a sector
  // is not in the 64 of the one before it.
  reg [10:0] arm=0;reg seek=0;wire signed [10:0] drive_pcm;
  always @(posedge clk)begin seek<=0;if(block_valid&&block_ready)begin arm<=block_lba[16:6];seek<=arm!=block_lba[16:6];end end
  palim_drive_sound_compact player(.clk(clk),.reset(reset),.motor(drive_motor),.floppy_step(drive_step),.hd_seek(seek),.volume(sound_sync[4:3]),.sample_out(drive_pcm));
  // Levels of the menu that act at once: {drives, speaker off, volume}.
  (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [4:0] sound_meta=0,sound_sync=0;
  always @(posedge clk)begin sound_meta<=audio_settings;sound_sync<=sound_meta;end
  wire program_write,program_valid;wire [11:0] program_address;wire [7:0] program_data;
  pcs286_mister_dsp_program dsp_program(.host_clk(video_clk),.host_write(dsp_write),.host_address(dsp_address),.host_data(dsp_data),.host_valid(dsp_valid),
   .clk(clk),.write(program_write),.address(program_address),.data(program_data),.valid(program_valid));
  // The drive of the CD-ROM is in this clock too: its samples join the mix here.
  pcs286_mister_sound card(.clk(clk),.reset(reset),.blaster(card_fitted==0),.fm(!card_fitted[1]),
   .io_valid(pc_io_valid),.io_write(pc_io_write),.io_port(pc_io_port),.io_wdata(pc_io_wdata),
   .io_ready(pc_io_ready),.io_rsp_valid(pc_io_rsp_valid),.io_rsp_ready(pc_io_rsp_ready),.io_rdata(pc_io_rdata),.io_error(pc_io_error),
   .next_valid(card_next_valid),.next_ready(card_next_ready),.next_rsp_valid(card_next_rsp_valid),.next_rsp_ready(card_next_rsp_ready),
   .next_rdata(card_next_rdata),.next_error(card_next_error),
   .drq(audio_drq1),.dack_valid(audio_dack1),.dack_type(audio_dack1_type),.dack_wdata(audio_dack1_wdata),.dack_done(audio_dack1_done),.dack_rdata(audio_dack1_rdata),
   .irq(audio_irq),.program_write(program_write),.program_address(program_address),.program_data(program_data),.program_valid(program_valid),
   .cd_left(cd_left),.cd_right(cd_right),.speaker(pc_speaker&&!sound_sync[2]),.drives(drive_pcm),.volume(sound_sync[0] ? 2'd2 : sound_sync[1] ? 2'd0 : 2'd1),
   .audio_left(audio_left),.audio_right(audio_right));
  assign rsp_data=audio_next_data;
 end else begin:no_audio
  assign card_next_valid=pc_io_valid;assign pc_io_ready=card_next_ready;assign pc_io_rsp_valid=card_next_rsp_valid;
  assign card_next_rsp_ready=pc_io_rsp_ready;assign pc_io_rdata=card_next_rdata;assign pc_io_error=card_next_error;
  // Build without the sound card (pcs286_options.vh): the PC speaker alone
  // reaches the MiSTer audio output, through the synchronizer and speaker
  // filter of the card host path (pcs286_mister_speaker).
  wire signed [15:0] board_left,board_right;
  pcs286_mister_speaker speaker(.service_clk(video_clk),.machine_reset_n(cold_reset_n),.pc_speaker(pc_speaker),
   .speaker_volume(audio_settings[2] ? 2'd3 : 2'd0),.audio_left(board_left),.audio_right(board_right));
  if(CDROM_ENABLE)begin:cd_audio
   pcs286_mister_cd_mix mixer(.cd_clk(clk),.cd_valid(cd_valid),.cd_left(cd_left),.cd_right(cd_right),
    .clk(video_clk),.audio_left(board_left),.audio_right(board_right),.mix_left(audio_left),.mix_right(audio_right));
  end else begin:no_cd_audio
   assign audio_left=board_left;assign audio_right=board_right;
  end
  assign audio_irq=0;assign audio_drq1=0;assign audio_dack1_done=0;assign audio_dack1_rdata=8'hff;
  if(DIAG_VIDEO)begin:board_probe
   // Board probe registers 12-15 of the video diagnostic port (3DEh index,
   // 3DFh data; 0-11 in rtl/pcs286_pvga_video.sv): 12 {startup selector shows
   // the machine picture, present fault, boot failed, video reset released,
   // cold reset released, VGA configured, master ready, boot done}; 13 frames
   // the startup selector accepted; 14 5Ah; 15 A5h. Both inputs come from
   // pcs286.sv already in this clock.
   reg [3:0] board_index=0;reg board_read=0;reg [7:0] accepted_frames=0;
   wire board_accept=req_valid&&req_ready&&req_io;
   always @(posedge video_clk)begin
    if(board_accept&&req_write&&req_addr==20'h3de)board_index<=req_data[3:0];
    if(board_accept)board_read<=!req_write&&req_addr==20'h3df;
    if(diag_frame)accepted_frames<=accepted_frames+1'b1;
   end
   wire [7:0] board_value=board_index==12?{diag_selected,present_fault,boot_failed,video_reset_n,cold_reset_n,configured,master_ready,boot_done}:
    board_index==13?accepted_frames:board_index==14?8'h5a:8'ha5;
   assign rsp_data=board_read&&board_index>=12?board_value:audio_next_data;
  end else begin:no_board_probe
   assign rsp_data=audio_next_data;
  end end endgenerate
 pcs286_pvga_video #(.EXTERNAL_SYNC_COMPAT(1),.MISTER_SCANOUT(1),.MASTER_CLOCK(REGULAR_VIDEO),.DIAG_PORT(DIAG_VIDEO)) video(.req_valid(audio_next),.req_ready(audio_next_ready),.rsp_valid(audio_next_rsp),.rsp_error(audio_next_error),.rsp_data(audio_next_data),.scan_config(video_scan),.vclk_select(video_clock_select),.pclk_divided(video_clock_divided),.master_dot(master_dot),.master_ready(master_ready),.clk(video_clk),.reset_n(video_reset_n),.backend_valid(vmem_valid),.backend_write(vmem_write),.backend_ready(vmem_ready),
  .backend_rsp(vmem_rsp),.backend_error(vmem_error),.backend_addr(vmem_addr),.backend_wdata(vmem_wdata),.backend_mask(vmem_mask),.backend_rdata(vmem_rdata),
  .hsync(hs),.vsync(vs),.red(r),.green(g),.blue(b),.*);
 pcs286_mister_memory #(.BOOT_WORDS(PRIVATE_BIOS ? 65536 : `PCS286_VIDEO_BOOT_WORDS),.LINEAR_ROM(PRIVATE_BIOS)) storage(.clk(video_clk),.mem_clk(mem_clk),.physical_reset_n(cpu_locked&&video_locked),.reset_n(cold_reset_n),
  .req_valid(mr),.req_ready(mready),.req_write(mw),.req_target(mt),.req_offset(ma),.req_data(md),.rsp_valid(mrsp),.rsp_error(merror),.rsp_data(mrd),.rsp_line(mline),
  .backend_valid(vmem_valid),.backend_write(vmem_write),.backend_ready(vmem_ready),.backend_rsp(vmem_rsp),.backend_error(vmem_error),
  .backend_addr(vmem_addr),.backend_wdata(vmem_wdata),.backend_mask(vmem_mask),.backend_rdata(vmem_rdata),.*);
 reg pending_marker=0,marker_memory=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] marker_sync=0;
 always @(posedge video_clk)if(!cold_reset_n)marker_sync<=0;else marker_sync<={marker_sync[0],marker_memory};
 wire marker_committed=marker_sync[1];
 always @(posedge mem_clk)if(!ram_dst_up)begin pending_marker<=0;marker_memory<=0;end
  else begin
   if(mr&&mready)pending_marker<=mw&&mt==0&&ma==24'h133000&&md==8'hcc;
   if(mrsp&&pending_marker&&!merror)marker_memory<=1;
  end
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] halt_sync=0,failure_sync=0;
 // An unconfigured calendar is guest-visible firmware state, not a failed
 // FPGA in the private BIOS profile. CPU/loader/video failures still fence.
 always @(posedge video_clk)begin halt_sync<={halt_sync[0],cpu_halted};failure_sync<={failure_sync[0],cpu_failed||(!PRIVATE_BIOS&&rtc_calendar_error)};end
 reg [25:0] heartbeat=0;reg [31:0] watchdog=0;reg timed_out=0,ever_ready=0,clock_failed=0;
 // Only the authored diagnostic has a completion marker. Normal firmware may
 // remain in Setup indefinitely; its heartbeat is never a POST-pass claim.
`ifdef PCS286_FLOPPY_DIAGNOSTIC
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] floppy_marker_sync=0;
 always @(posedge clk)if(!cpu_start[2])floppy_marker_sync<=0;else floppy_marker_sync<={floppy_marker_sync[0],marker_committed};
 wire [255:0] floppy_probe;wire floppy_complete,floppy_failed;
 pcs286_floppy_witness witness(.clk(clk),.reset(!cpu_start[2]),.enabled(!reset),
  .cpu_pe(diagnostic[4]),.cpu_reset(diagnostic[3]),.reset_pending(diagnostic[2]),
  .fdc_read(diagnostic[1]),.dma_beat(diagnostic[0]),.dma_address(diagnostic[95:64]),
  .media_beat(fdc_media_valid&&fdc_media_ready),.media_720(fdc_media_720),
  .mcu_ready(sd_service_ready),.media_present(fdc_media_present),
  .service_error(sd_quarantined||sd_rejected!=0),.cpu_halted(cpu_halted),
  .guest_verified(floppy_marker_sync[1]),.complete(floppy_complete),.failed(floppy_failed),.probe(floppy_probe));
 pcs286_floppy_probe floppy_status(.clk(clk),.probe(floppy_probe));
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] floppy_ok_sync=0,floppy_error_sync=0;
 always @(posedge video_clk)if(!cold_reset_n)begin floppy_ok_sync<=0;floppy_error_sync<=0;end
  else begin floppy_ok_sync<={floppy_ok_sync[0],floppy_complete};floppy_error_sync<={floppy_error_sync[0],floppy_failed};end
 wire diagnostic_ok=floppy_ok_sync[1],diagnostic_failed=floppy_error_sync[1];
`else
 wire diagnostic_ok=1'b1,diagnostic_failed=1'b0;
`endif
 wire passed=diagnostic_ok&&!PRIVATE_BIOS&&marker_committed&&halt_sync[1]&&configured&&refresh_count>8;
 wire failed=diagnostic_failed||boot_failed||fault||failure_sync[1]||timed_out||clock_failed;
 always @(posedge video_clk)begin
  heartbeat<=heartbeat+1'b1;
  if(cold_reset_n)ever_ready<=1;if(!host_video_reset_sync[1])begin ever_ready<=0;clock_failed<=0;end else if(ever_ready&&!cold_reset_n)clock_failed<=1;
  if(!cold_reset_n)begin red<=0;green<=0;blue<=0;hsync<=1;vsync<=1;watchdog<=0;timed_out<=0;end
  else begin
   if(!PRIVATE_BIOS&&!passed&&watchdog<32'd1687500000)watchdog<=watchdog+1'b1;
   if(!PRIVATE_BIOS&&watchdog==32'd1687500000)timed_out<=1;
   red<=failed?0:r;green<=failed?0:g;blue<=failed?0:b;hsync<=failed?1'b1:hs;vsync<=failed?1'b1:vs;
  end
 end
 assign led_n=failed?heartbeat[20]:passed?1'b0:heartbeat[24];
