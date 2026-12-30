# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Explicit framework contracts when CLK_VIDEO differs from HPS clk_sys.
# Do not exclude the service/presentation clock pair as a whole.
set pixel_clocks [get_clocks {pcs286_pixel25 pcs286_pixel28}]
if {[get_collection_size $pixel_clocks]!=2} {error "Missing regular-video framework clocks"}

proc pcs286_held_video_control {pattern clocks} {
 set source [get_registers $pattern]
 if {[get_collection_size $source]==0} {error "Missing regular-video framework held control $pattern"}
 set_max_delay 30.000 -from $source -to $clocks
 set_false_path -hold -from $source -to $clocks
}
# ARM configuration, held after the configuration command. cfg_done is the
# one-time enable of the input-frame measurement, not a streaming data bit.
foreach pattern {cfg_done LFB_EN LFB_FLT lowlat HDMI_PR FREESCALE subcarrier} {
 pcs286_held_video_control $pattern $pixel_clocks
}
# OSD parameters are written before the command enables the overlay. Its
# video-side enable is qualified at frame boundaries. These are held window
# attributes; pixel RAM data and all video-to-video paths stay timed normally.
foreach field {osd_h osd_w osd_t infoh infow infox infoy} {
 pcs286_held_video_control "vga_osd|${field}\[*\]" $pixel_clocks
}
foreach field {info osd_enable} {pcs286_held_video_control "vga_osd|$field" $pixel_clocks}
# The mode class is held for the existing 32-service-cycle epoch fence.
# Include its combinational fanout into the framework's timing measurements.
set held_mode [pcs286_regular_mode {emu|machine|regular.domain}]
set_max_delay 30.000 -from $held_mode -to $pixel_clocks
set_false_path -hold -from $held_mode -to $pixel_clocks

# video_calc publishes stable measurements through the HPS parameter reader.
# Geometry is updated at frame boundaries; vid_fclks counts one complete
# frame, then holds, before the delayed vid_nres notification is published.
set readback [get_registers {emu|host|video_calc|dout[*]}]
if {[get_collection_size $readback]<16} {error "Missing regular-video framework measurement reader"}
# vid_int is constant in this progressive-only core (VGA_F1 is tied low).
foreach field {vid_hcnt vid_vcnt vid_ccnt vid_nres vid_pixrep vid_de_h vid_de_v vid_fclks} {
 set measured [get_registers "emu|host|video_calc|${field}\[*\]"]
 if {[get_collection_size $measured]==0} {error "Missing regular-video framework measurement $field"}
 set_max_delay 30.000 -from $measured -to $readback
 set_false_path -hold -from $measured -to $readback
}
# Inherited stable-level VS samplers use a first sample plus an equality
# qualifier, or a two-register chain. Exclude only their raw asynchronous
# inputs; the service-clock paths between their stages remain timed.
foreach pattern {vs_r vs_old vs_d0 vs_d1 vsd} {
 set first [get_registers $pattern]
 if {[get_collection_size $first]==0} {error "Missing regular-video framework VS sampler $pattern"}
 set_false_path -from $pixel_clocks -to $first
}

# Scaler output margin, fitter only. ascal's output side runs on the
# framework HDMI clock, compiled at 148.5 MHz (6.732 ns) and retuned by the
# HPS at run time. Its line and frame counters, vertical accumulator and
# divider pipeline are single-cycle paths at that clock (their enables are
# evaluated every cycle), so none is a multicycle or false path. Fitter seeds
# leave a different one of them within 0.2 ns of the period, either side.
# Only quartus_fit adds 0.500 ns of setup uncertainty between HDMI-clock
# registers, so that placement closes them with that margin. quartus_sta
# (sign-off and guards) reads the unchanged requirement; no setup or hold
# check is relaxed. The margin was 0.300 ns until the palim_wd37c65 change,
# whose fitter seeds 1 and 2 left -0.047 and -0.081 ns in these paths.
if {$::quartus(nameofexecutable) eq "quartus_fit"} {
 set scaler_clock [get_clocks {pll_hdmi|pll_hdmi_inst|altera_pll_i|*[0].*|divclk}]
 if {[get_collection_size $scaler_clock]!=1} {error "Missing framework HDMI scaler clock"}
 set_clock_uncertainty -add -setup -from $scaler_clock -to $scaler_clock 0.500
}
