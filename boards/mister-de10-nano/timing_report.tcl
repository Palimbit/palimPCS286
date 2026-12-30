# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). Native and framework timing are explicit.
# Workflow reference: PCS86 tools/report-mister-timing.tcl,607221ad (read-only).
package require ::quartus::sta
project_open PCS286
create_timing_netlist
read_sdc
update_timing_netlist
report_clocks -file output_files/native-clocks.rpt
report_clock_transfers -file output_files/native-transfers.rpt
report_ucp -file output_files/native-unconstrained.rpt
report_exceptions -file output_files/native-exceptions.rpt
check_timing -include {no_clock multiple_clock generated_clock loops partial_input_delay partial_output_delay} -file output_files/native-checks.rpt
set conditions {}
foreach_in_collection op [get_available_operating_conditions] {lappend conditions $op}
delete_timing_netlist
set receipt [open output_files/native-timing.tsv w]
puts $receipt "corner\tmodel\tcheck\tslack_ns"
set corner 0;set failed 0
foreach op $conditions {
 # Recreate for each supported corner. Updating HPS buried-FF annotations
 # in place can hit Quartus21.1 A2T recursive visitor internal errors.
 # Every corner still uses its full actual delay model; none is skipped.
 create_timing_netlist $op
 read_sdc
 update_timing_netlist
 set model [get_operating_conditions_info $op -model]
 set cpu_clock [get_clocks {emu|clocks|cpu_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
 set video_clock [get_clocks {emu|clocks|video_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
 set memory_clock [get_clocks {emu|clocks|cpu_pll|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}]
 set audio_clock [get_clocks FPGA_CLK2_50]
 set pixel25_clock [get_clocks pcs286_pixel25]
 set pixel28_clock [get_clocks pcs286_pixel28]
 set dq [get_ports {SDRAM_DQ[*]}]
 set outputs [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_CKE SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE SDRAM_DQML SDRAM_DQMH}]
 if {[get_collection_size $cpu_clock]!=1 || [get_collection_size $video_clock]!=1 || [get_collection_size $memory_clock]!=1 || [get_collection_size $dq]!=16 || [get_collection_size $outputs]!=38} {error "Missing native clock or physical timing endpoints"}
 foreach type {setup hold recovery removal} {
  set paths [get_timing_paths -$type -npaths 1]
  foreach_in_collection path $paths {
   set slack [get_path_info $path -slack];puts $receipt "$corner\t$model\tglobal-$type\t$slack"
   if {$slack<0} {set failed 1}
  }
  report_timing -$type -npaths 8 -detail full_path -file output_files/native-c$corner-$type.rpt
 }
 foreach type {setup hold} {
  foreach group {cpu memory cpu-to-memory memory-to-cpu video pixel25 pixel28 audio50 sdram-input sdram-output} {
   if {$group eq "cpu"} {set paths [get_timing_paths -$type -from_clock $cpu_clock -to_clock $cpu_clock -npaths 1]}
   if {$group eq "memory"} {set paths [get_timing_paths -$type -from_clock $memory_clock -to_clock $memory_clock -npaths 1]}
   if {$group eq "cpu-to-memory"} {set paths [get_timing_paths -$type -from_clock $cpu_clock -to_clock $memory_clock -npaths 1]}
   if {$group eq "memory-to-cpu"} {set paths [get_timing_paths -$type -from_clock $memory_clock -to_clock $cpu_clock -npaths 1]}
   if {$group eq "video"} {set paths [get_timing_paths -$type -from_clock $video_clock -to_clock $video_clock -npaths 1]}
   if {$group eq "pixel25"} {
    if {[get_collection_size $pixel25_clock]!=1} {error "Missing regular 25MHz presentation clock"}
    set paths [get_timing_paths -$type -from_clock $pixel25_clock -to_clock $pixel25_clock -npaths 1]
   }
   if {$group eq "pixel28"} {
    if {[get_collection_size $pixel28_clock]!=1} {error "Missing regular 28MHz presentation clock"}
    set paths [get_timing_paths -$type -from_clock $pixel28_clock -to_clock $pixel28_clock -npaths 1]
   }
   if {$group eq "audio50"} {
    if {[get_collection_size $audio_clock]!=1} {error "Missing 50MHz audio root clock"}
    set paths [get_timing_paths -$type -from_clock $audio_clock -to_clock $audio_clock -npaths 1]
   }
   if {$group eq "sdram-input"} {set paths [get_timing_paths -$type -from $dq -npaths 1]}
   if {$group eq "sdram-output"} {set paths [get_timing_paths -$type -to $outputs -npaths 1]}
   if {[get_collection_size $paths]!=1} {error "Untimed native $group/$type"}
   foreach_in_collection path $paths {
    set slack [get_path_info $path -slack];puts $receipt "$corner\t$model\t$group-$type\t$slack"
    if {$slack<0} {set failed 1}
   }
  }
 }
 delete_timing_netlist
 incr corner
}
close $receipt
project_close
if {$corner<2} {error "Fast/slow operating conditions missing"}
if {$failed} {error "Negative timing margin; candidate not qualified"}
puts "PASS PCS286 MiSTer timing across$corner operating conditions"
