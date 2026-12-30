// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The PCS 286 on the pins of the SiDi (EP4CE22F17C8, one 16-bit SDRAM).
// Not finished: nothing here has run on a board.
`timescale 1ns/1ps
module pcs286_sidi_top #(parameter SLOW_ENGINE=2,ADLIB=0,ADLIB_COMPACT=2,SOUND_BLASTER=0,CDROM=0,EMS=0,DRIVE_SOUND=0)(input wire CLOCK_27,SPI_SCK,SPI_DI,SPI_SS2,SPI_SS3,CONF_DATA0,UART_RXD,output wire UART_TXD,inout wire SPI_DO,
 output wire [12:0] SDRAM_A,output wire [1:0] SDRAM_BA,output wire SDRAM_nCS,SDRAM_nRAS,SDRAM_nCAS,SDRAM_nWE,SDRAM_CKE,SDRAM_CLK,SDRAM_DQML,SDRAM_DQMH,
 inout wire [15:0] SDRAM_DQ,output wire [5:0] VGA_R,VGA_G,VGA_B,output wire VGA_HS,VGA_VS,LED,AUDIO_L,AUDIO_R);
 wire clk,cpu_clk,video_clk,locked;
`ifdef PCS286_SIDI_CPU_16
 wire cpu_mark;
`endif
wire [1:0] vclk_select;
 pcs286_sidi_clocks clocks(.clock_27(CLOCK_27),.select_25(!vclk_select[0]),.clk(clk),.cpu_clk(cpu_clk),
`ifdef PCS286_SIDI_CPU_16
  .cpu_mark(cpu_mark),
`endif
  .sdram_clk(SDRAM_CLK),.video_clk(video_clk),.locked(locked));
 reg [2:0] up=0;always @(posedge clk or negedge locked)if(!locked)up<=0;else up<={up[1:0],1'b1};
 reg [2:0] video_up=0;always @(posedge video_clk or negedge locked)if(!locked)video_up<=0;else video_up<={video_up[1:0],1'b1};
 wire reset=!up[2];wire miso,run,flush,storage_failed,machine_failed,initialized;wire [2:0] ram_mib;wire [1:0] volume,sound_card;wire speaker_on,sound_irq7,cd_fitted,cpu_fast,ems_fitted;wire [1:0] drive_volume;
 assign SPI_DO=(!SPI_SS2||!SPI_SS3||!CONF_DATA0)?miso:1'bz;
 wire load_valid,load_ready;wire [15:0] load_word,load_data;
 wire osd_write,osd_enabled;wire [10:0] osd_address;wire [7:0] osd_data;
 wire key_valid,key_ready;wire [7:0] key_data;wire mouse_event;wire [2:0] mouse_buttons;wire [8:0] mouse_dx,mouse_dy;
 wire fp,f720,fw,fv,fwr,fr,frv,frr,fe;wire [20:0] fa;wire [7:0] fwd,frd;
 wire sound_write,sound_valid,audio_right;wire [11:0] sound_address;wire [7:0] sound_data;
 wire dp,d40,dw,bv,br,bw,blv,brv,brr,be;wire [31:0] bl;wire [7:0] bri,bli;wire [15:0] brd,bld;
 wire cd_hold,dq,dqr,dt,dtr,dtv,dth;wire [13:0] dqa;wire [12:0] dta;wire [15:0] dqd,dtd;
 wire cd_valid,cd_sof,cd_clock,cd_reset,cd_enable,cd_first;wire [7:0] cd_data,cd_byte,cd_command,cd_reply;wire [10:0] cd_count;
 // 3 s of the 32768 Hz enable.
 wire slow_tick;
 pcs286_sidi_storage #(.SLOW_ENGINE(SLOW_ENGINE),.CDROM(CDROM),.SWAP_EMPTY_TICKS(98304)) storage(.clk(clk),.slow_tick(slow_tick),.reset(reset),.sck(SPI_SCK),.mosi(SPI_DI),.ss_data_n(SPI_SS2),.ss_osd_n(SPI_SS3),.ss_user_n(CONF_DATA0),.miso(miso),
  .run(run),.ram_mib(ram_mib),.volume(volume),.speaker_on(speaker_on),.sound_card(sound_card),.sound_irq7(sound_irq7),.cd_fitted(cd_fitted),.cpu_fast(cpu_fast),.ems_fitted(ems_fitted),.drive_volume(drive_volume),.flush(flush),.failed(storage_failed),.load_valid(load_valid),.load_ready(load_ready),.load_word(load_word),.load_data(load_data),
  .sound_write(sound_write),.sound_address(sound_address),.sound_data(sound_data),.sound_valid(sound_valid),
  .osd_write(osd_write),.osd_address(osd_address),.osd_data(osd_data),.osd_enabled(osd_enabled),.key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),
  .mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),
  .floppy_present(fp),.floppy_720(f720),.floppy_writable(fw),.floppy_valid(fv),.floppy_write(fwr),.floppy_ready(fr),.floppy_address(fa),.floppy_wdata(fwd),
  .floppy_rsp_valid(frv),.floppy_rsp_ready(frr),.floppy_rdata(frd),.floppy_error(fe),
  .disk_present(dp),.disk_40(d40),.disk_writable(dw),.block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),.block_read_index(bri),.block_read_data(brd),
  .block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),.block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be),
  .battery_active(ca),.battery_address(cs),.battery_write(cw),.battery_data(cd),.battery_busy(cy),.battery_changed(cc),.battery_index(ci),.battery_q(cq),
  .cd_valid(cd_valid),.cd_sof(cd_sof),.cd_data(cd_data),.cd_clock(cd_clock),.cd_reset(cd_reset),.cd_enable(cd_enable),.cd_first(cd_first),.cd_byte(cd_byte),.cd_command(cd_command),.cd_count(cd_count),.cd_reply(cd_reply),.cd_hold(cd_hold));
 wire ca,cs,cw,cy,cc;wire [7:0] cd,cq;wire [5:0] ci;
 wire rv,rr,rw,rsv,rsr,re;wire [1:0] rt;wire [23:0] ro;wire [7:0] rwd,rrd,rwh,rrh;wire rword;
 wire hv,hw,hr,hrsp;wire [15:0] ha;wire [31:0] hwd,hrd;wire [3:0] hm;wire sv,sr,srsp,midle;wire [15:0] sa;wire [127:0] sd;
 wire ce,hs,vs,vis,border;wire [4:0] r,b;wire [5:0] g;wire [11:0] x;wire [10:0] y;wire speaker,audio;wire [2:0] serial_out;
 pcs286_sidi_machine #(.SLOW_ENGINE(SLOW_ENGINE),.ADLIB(ADLIB),.ADLIB_COMPACT(ADLIB_COMPACT),.SOUND_BLASTER(SOUND_BLASTER),.CDROM(CDROM),.EMS(EMS),.DRIVE_SOUND(DRIVE_SOUND)) machine(
  .cd_valid(cd_valid),.cd_sof(cd_sof),.cd_data(cd_data),.cd_clock(cd_clock),.cd_reset(cd_reset),.cd_enable(cd_enable),.cd_first(cd_first),.cd_byte(cd_byte),.cd_command(cd_command),.cd_count(cd_count),.cd_reply(cd_reply),.cd_hold(cd_hold),
  .disc_put(dq),.disc_put_ready(dqr),.disc_put_at(dqa),.disc_put_data(dqd),.disc_take(dt),.disc_take_ready(dtr),.disc_take_at(dta),.disc_valid(dtv),.disc_right(dth),.disc_data(dtd),
  .sound_write(sound_write),.sound_address(sound_address),.sound_data(sound_data),.sound_valid(sound_valid),.audio_right(audio_right),.slow_tick(slow_tick),.clk(clk),.cpu_clk(cpu_clk),
`ifdef PCS286_SIDI_CPU_16
  .cpu_mark(cpu_mark),
`endif
  .video_clk(video_clk),.cold_reset_n(up[2]),.run(run&&initialized),.ram_mib(ram_mib),.volume(volume),.speaker_on(speaker_on),.sound_card(sound_card),.sound_irq7(sound_irq7),.cd_fitted(cd_fitted),.cpu_fast(cpu_fast),.ems_fitted(ems_fitted),.drive_volume(drive_volume),
  .ram_valid(rv),.ram_ready(rr),.ram_write(rw),.ram_target(rt),.ram_offset(ro),.ram_wdata(rwd),.ram_word(rword),.ram_wdata_high(rwh),.ram_rdata_high(rrh),.ram_rsp_valid(rsv),.ram_rsp_ready(rsr),.ram_error(re),.ram_rdata(rrd),
  .vmem_valid(hv),.vmem_write(hw),.vmem_ready(hr),.vmem_rsp(hrsp),.vmem_error(1'b0),.vmem_addr(ha),.vmem_wdata(hwd),.vmem_mask(hm),.vmem_rdata(hrd),
  .scan_valid(sv),.scan_reserved(),.scan_addr(sa),.scan_ready(sr),.scan_rsp(srsp),.scan_data(sd),.vmem_idle(midle),
  .floppy_present(fp),.floppy_720(f720),.floppy_writable(fw),.floppy_valid(fv),.floppy_write(fwr),.floppy_ready(fr),.floppy_address(fa),.floppy_wdata(fwd),
  .floppy_rsp_valid(frv),.floppy_rsp_ready(frr),.floppy_rdata(frd),.floppy_error(fe),
  .disk_present(dp),.disk_40(d40),.disk_writable(dw),.block_valid(bv),.block_ready(br),.block_write(bw),.block_lba(bl),.block_read_index(bri),.block_read_data(brd),
  .block_load_valid(blv),.block_load_index(bli),.block_load_data(bld),.block_rsp_valid(brv),.block_rsp_ready(brr),.block_error(be),
  .battery_active(ca),.battery_address(cs),.battery_write(cw),.battery_data(cd),.battery_busy(cy),.battery_changed(cc),.battery_index(ci),.battery_q(cq),
  .key_valid(key_valid),.key_data(key_data),.key_ready(key_ready),.mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),
  .serial_in({UART_RXD,4'hf}),.serial_out(serial_out),.speaker(speaker),.audio(audio),.vclk_select(vclk_select),.pixel_ce(ce),.hsync(hs),.vsync(vs),.visible(vis),.border(border),
  .red(r),.green(g),.blue(b),.raster_x(x),.raster_y(y),.failed(machine_failed));
 assign UART_TXD=serial_out[2];
 pcs286_sidi_memory memory(.clk(clk),.reset_n(up[2]),.video_clk(video_clk),.video_reset_n(video_up[2]),.flush(flush),.initialized(initialized),
  .load_valid(load_valid),.load_ready(load_ready),.load_word(load_word),.load_data(load_data),
  .req_valid(rv),.req_ready(rr),.req_write(rw),.req_target(rt),.req_offset(ro),.req_data(rwd),.req_word(rword),.req_data_high(rwh),.rsp_data_high(rrh),.rsp_valid(rsv),.rsp_ready(rsr),.rsp_error(re),.rsp_data(rrd),
  .host_valid(hv),.host_write(hw),.host_addr(ha),.host_wdata(hwd),.host_mask(hm),.host_ready(hr),.host_rsp(hrsp),.host_rdata(hrd),
  .scan_valid(sv),.scan_addr(sa),.scan_ready(sr),.scan_rsp(srsp),.scan_data(sd),.idle(midle),
  .disc_put(dq),.disc_put_ready(dqr),.disc_put_at(dqa),.disc_put_data(dqd),.disc_take(dt),.disc_take_ready(dtr),.disc_take_at(dta),.disc_valid(dtv),.disc_right(dth),.disc_data(dtd),
  .dram_addr(SDRAM_A),.dram_ba(SDRAM_BA),.dram_dqm({SDRAM_DQMH,SDRAM_DQML}),.dram_cke(SDRAM_CKE),.dram_cs_n(SDRAM_nCS),.dram_ras_n(SDRAM_nRAS),
  .dram_cas_n(SDRAM_nCAS),.dram_we_n(SDRAM_nWE),.dram_dq(SDRAM_DQ));
 pcs286_sidi_osd osd(.clk(clk),.write(osd_write),.address(osd_address),.data(osd_data),.enabled(osd_enabled),.video_clk(video_clk),
  .running(run),.ce(ce),.clock_28(vclk_select[0]),.visible(vis),.border(border),.hs(hs),.vs(vs),.y(y),.rgb({r,g,b}),.red(VGA_R),.green(VGA_G),.blue(VGA_B),.hsync(VGA_HS),.vsync(VGA_VS));
 assign LED=!(storage_failed||machine_failed||!run);
 assign AUDIO_L=audio;assign AUDIO_R=audio_right;
endmodule
