# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Clock crossings of the sound. The sound card is a build option:
# PCS286_SOUND_CARD in pcs286_options.vh (docs/mister-build-options.md). This
# file reads that define, so the card endpoints are required exactly when the
# card is built; without the card only the PC speaker synchronizer of
# pcs286_mister_speaker is constrained.
# The card, its FM chip, its DSP and the mix run in the CPU clock. Their
# samples go to the framework's audio clock, whose group is cut by sys_top.sdc.
set options_channel [open pcs286_options.vh r];set options_text [read $options_channel];close $options_channel
set sound_card [regexp -line {^\s*`define\s+PCS286_SOUND_CARD\s*$} $options_text]
if {$sound_card} {
# First flip-flops of the DSP program's crossing and of the menu's levels.
foreach {name count} {{emu|machine|audio.dsp_program|toggle_sync[0]} 1 {emu|machine|audio.dsp_program|valid_sync[0]} 1 {emu|machine|audio.sound_meta[*]} 5} {
 set first [get_registers $name]
 if {[get_collection_size $first]!=$count} {error "Missing audio first synchronizer $name"}
 set_false_path -to $first
}
# A byte of the program and its address are held from one toggle to the next
# and taken after the toggle has passed two flip-flops of the CPU clock.
set program_from [get_registers {emu|machine|audio.dsp_program|held[*]}]
set program_to [get_registers {emu|machine|audio.dsp_program|address[*] emu|machine|audio.dsp_program|data[*]}]
if {[get_collection_size $program_from]!=20 || [get_collection_size $program_to]!=20} {error "Missing audio DSP program payload"}
set_max_delay 20.000 -from $program_from -to $program_to
set_min_delay -15.000 -from $program_from -to $program_to
} else {
# No card: the CPU-clock PC speaker bit enters the service clock through the
# two-stage synchronizer of pcs286_mister_speaker; nothing else of the audio
# host exists, and a leftover card register would mean a wrong option.
set speaker_first [get_registers {emu|machine|no_audio.speaker|speaker_sync[0]}]
if {[get_collection_size $speaker_first]!=1} {error "Missing audio speaker synchronizer"}
set_false_path -to $speaker_first
set card_left [get_registers -nowarn {emu|machine|audio.card|*}]
if {[get_collection_size $card_left]!=0} {error "Missing audio option: card registers in a build without PCS286_SOUND_CARD"}
}
