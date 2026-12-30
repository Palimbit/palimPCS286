// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Board wiring adapted from PCS86RW,
// Palimbit/OlivettiPCS86 607221ad; inherited GPL3+ boundary retained.
// Build options (sound card): pcs286_options.vh.
`include "pcs286_options.vh"
`include "build_id.v"
module emu (`include "sys/emu_ports.vh");
 assign ADC_BUS='z;assign USER_OUT='1;
 assign {SD_SCK,SD_MOSI,SD_CS}='z;
 assign {DDRAM_CLK,DDRAM_BURSTCNT,DDRAM_ADDR,DDRAM_DIN,DDRAM_BE,DDRAM_RD,DDRAM_WE}='0;
 assign {VGA_SL,VGA_F1,VGA_DISABLE,HDMI_FREEZE,HDMI_BLACKOUT,HDMI_BOB_DEINT}='0;
 assign {LED_DISK,LED_POWER,BUTTONS}='0;
 assign AUDIO_S=1'b1;assign AUDIO_MIX=0;
 assign VIDEO_ARX=13'd4;assign VIDEO_ARY=13'd3;
 `include "pcs286_conf.vh"
 wire [127:0] status;wire [1:0] buttons;wire [10:0] ps2_key;wire [24:0] ps2_mouse;
 reg new_vmode=0;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [5:0] display_flags1=0,display_flags2=0;
 wire clk,mem_clk,video_clk,cpu_locked,video_locked;
 pcs286_mister_clocks clocks(.clk_50m(CLK_50M),.cpu_clk(clk),.mem_clk(mem_clk),.video_clk(video_clk),
  .dram_clk(SDRAM_CLK),.cpu_locked(cpu_locked),.video_locked(video_locked));
 wire [35:0] ext_bus;assign ext_bus[32]=1'b0;
 // Image slots: 0 floppy A, 1 CMOS, 2 hard disk, 3 the trace capture or the
 // CD-ROM (ISO or CUE), 4 the image of the CUE (only with PCS286_CDROM).
`ifdef PCS286_CDROM
 localparam integer SLOTS=5,CDROM=1;
`else
 localparam integer SLOTS=4,CDROM=0;
`endif
 wire [SLOTS-1:0] img_mounted,sd_rd,sd_wr,sd_ack;wire [63:0] img_size;
 wire img_readonly,sd_buff_wr;wire [13:0] sd_buff_addr;
 // The trace capture (image slot 3, 1,600 ALM) is built only with PCS286_TRACE.
 // Without it the device has room for the HDMI scaler to close timing.
 // The data of the slots from 3 up are kept from the machine's drives.
`ifdef PCS286_TRACE
 reg [1:0] trace_ack_tail=0;
 always @(posedge video_clk)trace_ack_tail<={trace_ack_tail[0],sd_ack[3]};
`elsif PCS286_CDROM
 reg [1:0] trace_ack_tail=0;
 always @(posedge video_clk)trace_ack_tail<={trace_ack_tail[0],|sd_ack[4:3]};
`else
 wire [1:0] trace_ack_tail=2'b0;
`endif
 wire [7:0] sd_buff_dout,disk_din,sd_buff_din[SLOTS];wire [31:0] disk_lba,sd_lba[SLOTS];wire [5:0] sd_blk_cnt[SLOTS];
 wire ioctl_download,ioctl_wr,bios_ready,bios_failed,bios_write,bios_wait;
 wire dsp_write,dsp_valid;wire [11:0] dsp_address;wire [7:0] dsp_data;
 wire [15:0] ioctl_index,bios_word,bios_data;
 wire [26:0] ioctl_addr;
 wire [7:0] ioctl_dout;
 genvar n;generate for(n=0;n<3;n=n+1)begin:slots
  assign sd_lba[n]=disk_lba;assign sd_blk_cnt[n]=0;assign sd_buff_din[n]=disk_din;
 end endgenerate
`ifdef PCS286_CDROM
 wire [31:0] cd_lba;wire [5:0] cd_blk_cnt;wire [1:0] cd_rd;
 assign sd_lba[3]=cd_lba;assign sd_blk_cnt[3]=cd_blk_cnt;assign sd_lba[4]=cd_lba;assign sd_blk_cnt[4]=cd_blk_cnt;
`else
 assign sd_lba[3]=0;assign sd_blk_cnt[3]=0;
`endif
 wire [64:0] host_rtc;
 hps_io #(.CONF_STR(CONF_STR),.VDNUM(SLOTS),.WIDE(0),.BLKSZ(2)) host(
  .clk_sys(video_clk),.HPS_BUS(HPS_BUS),.EXT_BUS(ext_bus),.status(status),.buttons(buttons),.ps2_key(ps2_key),.ps2_mouse(ps2_mouse),.status_menumask({15'b0,!status[39]}),
  .new_vmode(display_flags2[5]),.RTC(host_rtc),
  .img_mounted(img_mounted),.img_size(img_size),.img_readonly(img_readonly),
  .sd_rd(sd_rd),.sd_wr(sd_wr),.sd_ack(sd_ack),.sd_lba(sd_lba),.sd_blk_cnt(sd_blk_cnt),
  .sd_buff_din(sd_buff_din),.sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),.sd_buff_wr(sd_buff_wr),
  .ioctl_download(ioctl_download),.ioctl_wr(ioctl_wr),.ioctl_index(ioctl_index),
  .ioctl_addr(ioctl_addr),.ioctl_dout(ioctl_dout),.ioctl_wait(bios_wait));
 pcs286_mister_bios bios_loader(.clk(video_clk),.ioctl_download(ioctl_download),.ioctl_wr(ioctl_wr),
  .ioctl_index(ioctl_index),.ioctl_addr(ioctl_addr),.ioctl_dout(ioctl_dout),
  .ready(bios_ready),.failed(bios_failed),.bios_write(bios_write),.bios_word(bios_word),.bios_data(bios_data),
  .program_write(dsp_write),.program_address(dsp_address),.program_data(dsp_data),.program_valid(dsp_valid));
 // A change of the fixed disk image restarts the machine as Reset does.
 wire disk_restart;
 pcs286_mister_disk_restart disk_change(.clk(video_clk),.mounted(img_mounted[2]),.image_size(img_size),.restart(disk_restart));
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] reset_sync=3;
 always @(posedge clk)if(!cpu_locked||!video_locked)reset_sync<=3;
 else reset_sync<={reset_sync[0],RESET||status[0]||buttons[1]||!bios_ready||disk_restart};
 wire ready,failed,led_n,key_valid,key_ready,key_overflow,video_ready;
 wire [7:0] key_data;
 pcs286_mister_keys keyboard_input(.host_clk(video_clk),.cpu_clk(clk),.reset_n(cpu_locked&&video_locked&&!reset_sync[1]),
  .guest_ready(ready),.osd_active(OSD_STATUS),.ps2_key(ps2_key),.key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),.overflow(key_overflow));
 // Host mouse to the PS/2 mouse on the keyboard controller's auxiliary port.
 wire mouse_event;wire [2:0] mouse_buttons;wire [8:0] mouse_dx,mouse_dy;
 pcs286_mister_mouse mouse_input(.host_clk(video_clk),.cpu_clk(clk),.reset_n(cpu_locked&&video_locked&&!reset_sync[1]),
  .ps2_mouse(ps2_mouse),.event_valid(mouse_event),.event_buttons(mouse_buttons),.event_dx(mouse_dx),.event_dy(mouse_dy));
 // The MiSTer's date and time to the clock chip, when its saved RAM is restored.
 wire host_time_valid,host_time_busy;wire [55:0] host_time;
 pcs286_mister_host_time board_time(.host_clk(video_clk),.cpu_clk(clk),.reset_n(cpu_locked&&video_locked),
  .rtc(host_rtc),.busy(host_time_busy),.valid(host_time_valid),.data(host_time));
 // The memory engine registers every pad and applies the XS-DS mask rule
 // (A12:A11 carry DQM while RAS is high) before that register.
 wire [1:0] pin_dqm;
 wire native_hs,native_vs,native_de,native_ce,native_selected,native_frame_valid;
 wire present_clk,present_reset_n,present_clock25,present_ready,present_fault;
 wire present_ce,present_hs,present_vs,present_de;wire [15:0] present_rgb;
 wire selected_output,frame_output;
 wire [319:0] trace_video;wire [7:0] trace_clock;
 // HPS also measures DE and CE. Signal changes of source, clock, dot
 // cadence or renderer even when the measured dimensions happen to match.
 wire [8:0] native_format={trace_video[55:50],trace_video[70],trace_video[67],trace_video[64]};
 wire [10:0] output_format={present_clock25,native_selected,native_selected?native_format:9'b0};
 reg [10:0] reported_format=0;
 always @(posedge video_clk)begin
  if (output_format!=reported_format &&
      (output_format[10:9]!=reported_format[10:9] || native_frame_valid)) begin
   reported_format<=output_format;
   new_vmode<=!new_vmode;
  end
 end
 wire [31:0] trace_refresh,trace_signals,trace_dram,trace_video_address,trace_cpu_address;
 wire [3:0] trace_events;
 wire [36:0] trace_ports;
 wire [95:0] trace_fault_info;
 wire [15:0] native_rgb,output_rgb;
 wire [4:0] red,blue;wire [5:0] green;
 assign {red,green,blue}=output_rgb;
 // The sound card is built only with PCS286_SOUND_CARD (pcs286_options.vh).
 // Without it the PC speaker alone drives AUDIO_L/AUDIO_R.
`ifdef PCS286_SOUND_CARD
 localparam integer SOUND_CARD=1;
`else
 localparam integer SOUND_CARD=0;
`endif
 // The 80286 with fewer registers (the same clock counts) only with PCS286_COMPACT_CPU.
`ifdef PCS286_COMPACT_CPU
 localparam integer COMPACT_CPU=1;
`else
 localparam integer COMPACT_CPU=0;
`endif
 // The 80287 in the coprocessor socket only with PCS286_NPX.
`ifdef PCS286_NPX
 localparam integer NPX_PRESENT=1;
`else
 localparam integer NPX_PRESENT=0;
`endif
 // The VL16C451 serial port on the framework's UART, which sys_top connects
 // to the HPS UART (Linux /dev/ttyS1) or the user port. Both ends are UARTs
 // with active-low modem lines, crossed by the framework (its RTS is our CTS,
 // its DTR our DSR). DCD follows DSR, as sys_top ties the HPS UART's DCD to
 // DSR; RI is inactive.
 wire [4:0] serial_in={UART_RXD,UART_CTS,UART_DSR,UART_DSR,1'b1};wire [2:0] serial_out;
 assign {UART_TXD,UART_RTS,UART_DTR}=serial_out;
 pcs286_mister_machine #(.PRIVATE_BIOS(1),.AUDIO_ENABLE(SOUND_CARD),.COMPACT_CPU(COMPACT_CPU),.REGULAR_VIDEO(1),.NPX_PRESENT(NPX_PRESENT),.CDROM_ENABLE(CDROM)) machine(.serial_in(serial_in),.serial_out(serial_out),
  .sound_clk(CLK_50M),.audio_settings(status[38:34]),.ram_setting(status[28:26]),.sound_card(status[31:30]),.sound_irq7(status[32]),.ems_enable(status[29]),
  .floppy_write_enable(status[24]),.dsp_write(dsp_write),.dsp_address(dsp_address),.dsp_data(dsp_data),.dsp_valid(dsp_valid),
  .audio_left(AUDIO_L),.audio_right(AUDIO_R),
  .clk(clk),.mem_clk(mem_clk),.video_clk(video_clk),.cpu_locked(cpu_locked),.video_locked(video_locked),.host_reset_n(!reset_sync[1]),
  .bios_write(bios_write),.bios_word(bios_word),.bios_data(bios_data),.bios_wait(bios_wait),
  .key_valid(key_valid),.key_data(key_data),.key_ready(key_ready),
  .mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),
  .host_time_valid(host_time_valid),.host_time(host_time),.host_time_busy(host_time_busy),
  .allow_writes(status[25]),.img_readonly(img_readonly),.img_mounted(img_mounted[2:0]),.img_size(img_size),
  .sd_rd(sd_rd[2:0]),.sd_wr(sd_wr[2:0]),.sd_lba(disk_lba),.sd_buff_din(disk_din),.sd_ack(sd_ack[2:0]),
`ifdef PCS286_CDROM
  .cd_enable(!status[33]),.cd_img_mounted(img_mounted[4:3]),.cd_sd_ack(sd_ack[4:3]),.cd_buff_wr(sd_buff_wr),.cd_sd_rd(cd_rd),.cd_sd_lba(cd_lba),.cd_sd_blk_cnt(cd_blk_cnt),
  .sd_buff_wr(sd_buff_wr&&!((|sd_ack[4:3])||(|trace_ack_tail))),
`else
  .cd_enable(1'b0),.cd_img_mounted(2'b0),.cd_sd_ack(2'b0),.cd_buff_wr(1'b0),.cd_sd_rd(),.cd_sd_lba(),.cd_sd_blk_cnt(),
  .sd_buff_wr(sd_buff_wr&&!(sd_ack[3]||(|trace_ack_tail))),
`endif
  .sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),
  .led_n(led_n),.hsync(native_hs),.vsync(native_vs),.red(native_rgb[15:11]),.green(native_rgb[10:5]),.blue(native_rgb[4:0]),
  .video_de(native_de),.pixel_enable(native_ce),.machine_ready(ready),.machine_failed(failed),.display_ready(video_ready),
  .present_clk(present_clk),.present_reset_n(present_reset_n),.present_clock25(present_clock25),.present_ready(present_ready),.present_fault(present_fault),
  .diag_selected(native_selected),.diag_frame(native_frame_valid),.present_ce(present_ce),.present_hs(present_hs),.present_vs(present_vs),.present_de(present_de),.present_rgb(present_rgb),
  .trace_video(trace_video),.trace_clock(trace_clock),.trace_refresh(trace_refresh),.trace_signals(trace_signals),.trace_dram(trace_dram),
  .trace_video_address(trace_video_address),.trace_cpu_address(trace_cpu_address),.trace_events(trace_events),.trace_ports(trace_ports),.trace_fault_info(trace_fault_info),
  .dram_addr(SDRAM_A),.dram_ba(SDRAM_BA),.dram_dqm(pin_dqm),.dram_dq(SDRAM_DQ),
  .dram_cke(SDRAM_CKE),.dram_cs_n(SDRAM_nCS),.dram_ras_n(SDRAM_nRAS),.dram_cas_n(SDRAM_nCAS),.dram_we_n(SDRAM_nWE));
 assign {SDRAM_DQMH,SDRAM_DQML}=pin_dqm;
 always @(posedge present_clk)begin
  display_flags1<={new_vmode,present_fault,failed,bios_failed,ioctl_download&&ioctl_index==0,bios_ready};display_flags2<=display_flags1;
 end
 pcs286_mister_startup_regular startup_video(.clk(present_clk),.reset_n(present_reset_n),.clock_25(present_clock25),.bios_ready(display_flags2[0]),
  .bios_downloading(display_flags2[1]),.bios_failed(display_flags2[2]),.machine_failed(display_flags2[3]||display_flags2[4]),
  .native_ready(present_ready),.native_hs(present_hs),.native_vs(present_vs),.native_de(present_de),.native_ce(present_ce),.native_rgb(present_rgb),
  .hs(VGA_HS),.vs(VGA_VS),.de(VGA_DE),.ce(CE_PIXEL),.rgb(output_rgb),
  .native_selected(selected_output),.frame_valid(frame_output));
 reg frame_toggle=0;
 always @(posedge present_clk)if(present_reset_n&&frame_output)frame_toggle<=!frame_toggle;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] selected_sync=0,frame_sync=0;
 reg frame_seen=0;
 always @(posedge video_clk)begin selected_sync<={selected_sync[0],selected_output};frame_sync<={frame_sync[0],frame_toggle};frame_seen<=frame_sync[1];end
 assign native_selected=selected_sync[1];assign native_frame_valid=frame_sync[1]^frame_seen;
`ifdef PCS286_TRACE
 pcs286_mister_co80_trace #(.CLOCK_PROBE(1)) trace_capture(.clk(video_clk),.arm(status[6]),.export_capture(status[7]),
  .native_selected(native_selected),.frame_valid(native_frame_valid),.native_hs(native_hs),.native_vs(native_vs),
  .native_de(native_de),.native_ce(native_ce),.video_state(trace_video),.refresh_count(trace_refresh),
  .signals({trace_clock,trace_signals[23:0]}),.dram_sample(trace_dram),.last_video_address(trace_video_address),.last_cpu_address(trace_cpu_address),.fault_info(trace_fault_info),
  .video_request(trace_events[0]),.video_response(trace_events[1]),.memory_request(trace_events[2]),.memory_response(trace_events[3]),
  .port_reset_n(trace_ports[36]),.port_accept(trace_ports[35]),.port_write(trace_ports[34]),
  .port_reply(trace_ports[33]),.port_error(trace_ports[32]),.port_address(trace_ports[31:16]),
  .port_wdata(trace_ports[15:8]),.port_rdata(trace_ports[7:0]),
  .mounted(img_mounted[3]),.readonly(img_readonly),.bus_idle(!(|(sd_rd[2:0]|sd_wr[2:0]|sd_ack[2:0]))&&!sd_buff_wr),
  .image_size(img_size),.ack(sd_ack[3]),.buffer_write(sd_buff_wr),.buffer_address(sd_buff_addr),.buffer_in(sd_buff_dout),
  .read_sector(sd_rd[3]),.write_sector(sd_wr[3]),.buffer_out(sd_buff_din[3]));
`elsif PCS286_CDROM
 assign sd_rd[4:3]=cd_rd;assign sd_wr[4:3]=2'b0;assign sd_buff_din[3]=8'b0;assign sd_buff_din[4]=8'b0;
`else
 assign sd_rd[3]=1'b0;assign sd_wr[3]=1'b0;assign sd_buff_din[3]=8'b0;
`endif
 assign VGA_SCALER=1'b0;
 assign CLK_VIDEO=present_clk;
 assign VGA_R={red,red[4:2]};assign VGA_G={green,green[5:4]};assign VGA_B={blue,blue[4:2]};
 assign LED_USER=failed||key_overflow||bios_failed||present_fault;
endmodule
