# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Clock crossings of the CD-ROM card (PCS286_CDROM, docs/mister-cdrom.md).
# Staged only with the option cdrom. The CPU clock and the service clock come
# from two PLLs.
set cd_disc {emu|machine|cdrom.card|disc}
# With the sound card its mix takes the samples in the CPU clock. Without it
# they cross to the service clock (pcs286_mister_cd_mix).
set cd_mixer {emu|machine|no_audio.cd_audio.mixer}
set cd_crossing [expr {!$sound_card}]
# First flip-flops of levels and toggles.
foreach name [list {emu|machine|cdrom.enable_sync[0]} "${cd_disc}|present_sync\[0\]" "${cd_disc}|word_sync\[0\]" "${cd_disc}|done_sync\[0\]" "${cd_disc}|gone_sync\[0\]" "${cd_disc}|req_sync\[0\]"] {
 set first [get_registers $name]
 if {[get_collection_size $first]!=1} {error "Missing CD-ROM synchronizer $name"}
 set_false_path -to $first
}
if {$cd_crossing} {
 set first [get_registers "${cd_mixer}|sample_sync\[0\]"]
 if {[get_collection_size $first]!=1} {error "Missing CD-ROM synchronizer ${cd_mixer}|sample_sync"}
 set_false_path -to $first
}
# Data held while its toggle crosses. A word of the disc is taken at most
# three CPU clocks after it changes and is held for eight service clocks.
foreach {name delay} [list "${cd_disc}|host_word\[*\]" 20.000 "${cd_disc}|host_error" 20.000 "${cd_disc}|req_lba\[*\]" 15.000] {
 set held [get_registers $name]
 if {[get_collection_size $held]==0} {error "Missing CD-ROM payload $name"}
 set_max_delay $delay -from $held
 set_min_delay -15.000 -from $held
}
if {$cd_crossing} {
set cd_samples [get_registers [list "${cd_mixer}|left\[*\]" "${cd_mixer}|right\[*\]"]]
# The fitter may duplicate a register; the copy is named as its original plus
# ~DUPLICATE and takes the same delays.
set cd_names {}
foreach_in_collection sample $cd_samples {
 lappend cd_names [regsub {~DUPLICATE.*$} [get_register_info -name $sample] {}]
}
if {[llength [lsort -unique $cd_names]]!=32} {error "Missing CD-ROM audio samples"}
set_max_delay 20.000 -to $cd_samples
set_min_delay -15.000 -to $cd_samples
}
# The disc's size and tracks change only while the drive has no disc. The
# service clock also reads them, so only the paths into the CPU clock are cut.
set cd_static [get_registers [list "${cd_disc}|host_raw" "${cd_disc}|host_leadout\[*\]" "${cd_disc}|tracks\[*\]"]]
if {[get_collection_size $cd_static]==0} {error "Missing CD-ROM disc state"}
set cd_cpu_clock [get_clocks {*|clocks|cpu_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
if {[get_collection_size $cd_cpu_clock]!=1} {error "Missing CPU clock"}
set_false_path -from $cd_static -to $cd_cpu_clock
