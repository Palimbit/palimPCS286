# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# MiSTer PCS286 only. Root clocks/PLL derivation come from sys/sys_top.sdc.
# The SDRAM runs on the 96 MHz memory clock of the CPU PLL; its pin clock is
# the third output of that PLL, 6510 ps after the fabric clock. Datasheet
# envelope (W9825G6KH-6 / AS4C32M16SB-7) at CL3, tAC 5.4 and tOH 2.5 ns, with
# 0.1 ns of allowance on each side. CL2 (tAC 6.0) left the read window about
# 0.5 ns short between the slow-setup and fast-hold corners in a real fit:
# not a measured timing certification of the owner's SDRAM module.
set memory_source [get_pins {*|clocks|cpu_pll|general[2].gpll~PLL_OUTPUT_COUNTER|divclk}]
if {[get_collection_size $memory_source]!=1} {error "Missing native SDRAM PLL output"}
create_generated_clock -name pcs286_sdram_ext -source $memory_source -divide_by 1 [get_ports SDRAM_CLK]
set data [get_ports {SDRAM_DQ[*]}]
set memory_outputs [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQ[*] SDRAM_CKE SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE SDRAM_DQML SDRAM_DQMH}]
if {[get_collection_size $data]!=16 || [get_collection_size $memory_outputs]!=38} {error "Incomplete MiSTer SDRAM pins"}
set_input_delay -clock pcs286_sdram_ext -max 5.500 $data
set_input_delay -clock pcs286_sdram_ext -min 2.400 $data
set_output_delay -clock pcs286_sdram_ext -max 1.700 $memory_outputs
set_output_delay -clock pcs286_sdram_ext -min -1.200 $memory_outputs
# A beat launched at an SDRAM edge is captured at the second fabric edge after
# it, not the first: tAC alone exceeds that. This is the edge the engine's
# READ_CAPTURE (CAS latency + 1) uses. Hold keeps its default check, one memory period before
# that capture edge, where the previous beat must still be present.
set memory_capture [get_clocks {*|clocks|cpu_pll|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}]
if {[get_collection_size $memory_capture]!=1} {error "Missing native memory clock"}
set_multicycle_path -setup -end 2 -from [get_clocks pcs286_sdram_ext] -to $memory_capture
# Acknowledged native transport for VGA register I/O. Cut only first control
# synchronizers; hold payload for the round trip and constrain its complete
# bundled data. The CPU RAM port is synchronous to the memory clock (same
# PLL, 2x): Timing Analyzer checks it as related clocks, with one exception
# below for the burst line.
foreach prefix [list {emu|machine|vga_crossing}] {
 foreach stage {request_sync response_sync src_up_sync dst_up_sync} {
  set first [get_registers "${prefix}|${stage}\[0\]"]
  if {[get_collection_size $first]!=1} {error "Missing native CDC stage $prefix/$stage"}
  set_false_path -to $first
 }
 set qfrom [get_registers "${prefix}|request_hold\[*\]"]
 set qto [get_registers "${prefix}|request_capture\[*\]"]
 set rfrom [get_registers "${prefix}|response_hold\[*\]"]
 set rto [get_registers [list "${prefix}|s_rsp_data*" "${prefix}|s_rsp_error*"]]
 foreach endpoints [list $qfrom $qto $rfrom $rto] {if {[get_collection_size $endpoints]==0} {error "Missing native bundled endpoint"}}
 set_max_delay 30.000 -from $qfrom -to $qto
 set_max_delay 30.000 -from $rfrom -to $rto
 set_false_path -hold -from $qfrom -to $qto
 set_false_path -hold -from $rfrom -to $rto
}
# The burst line that served a read stays unchanged from its reply until the
# memory domain accepts the next read, and the CPU side asks for that read
# only after it has taken the line. Setup into the CPU clock stays timed; the
# same-edge hold check cannot occur and is cut. The fitter does not insert
# delay on this bus against the CPU clock skew, so the check failed or passed
# by seed.
set line_from [get_registers {emu|machine|storage|core|bytes|rsp_line[*]}]
set line_to [get_registers {emu|machine|ram_crossing|line[*][*] emu|machine|ram_crossing|rsp_data[*]}]
if {[get_collection_size $line_from]==0 ||[get_collection_size $line_to]==0} {error "Missing native burst line endpoints"}
set_false_path -hold -from $line_from -to $line_to
# Video memory is block memory in the service clock; the SDRAM has no
# service-side data port. Only status crosses from the memory domain.
# The trace capture is a build option (PCS286_TRACE). Its probes are required
# with it; without it synthesis removes those that have no other reader, and
# the ones that remain keep the same exceptions.
set tracing [expr {[get_collection_size [get_registers -nowarn {emu|trace_capture|*}]]>0}]
foreach name {{emu|machine|storage|done_sync[0]} {emu|machine|storage|failed_sync[0]}} {
 set first [get_registers $name]
 if {[get_collection_size $first]!=1} {error "Missing memory-domain status synchronizer $name"}
 set_false_path -to $first
}
# The refresh counter is read only by the trace.
set refresh_first [get_registers -nowarn {emu|machine|storage|refresh_sync[0]}]
if {$tracing && [get_collection_size $refresh_first]!=1} {error "Missing memory-domain status synchronizer emu|machine|storage|refresh_sync[0]"}
if {[get_collection_size $refresh_first]>0} {set_false_path -to $refresh_first}
# The synchronized 'initialized' flag has no service-side consumer, and the
# diagnostic completion marker has none with the external BIOS; synthesis
# removes them. Cut them only where they are present.
set unused_status [get_registers -nowarn {emu|machine|storage|initialized_sync[0] emu|machine|marker_sync[0]}]
if {[get_collection_size $unused_status]>0} {set_false_path -to $unused_status}
# Passive trace of the memory clock, re-registered twice like the clock probe.
set memory_probe [get_registers -nowarn {emu|machine|memory_probe1[*]}]
if {$tracing && [get_collection_size $memory_probe]==0} {error "Missing memory trace probe"}
if {[get_collection_size $memory_probe]>0} {set_false_path -to $memory_probe}
foreach name {{emu|machine|boot_sync[0]} {emu|machine|failure_sync[0]} {emu|reset_sync[0]}} {
 set first [get_registers $name]
 if {[get_collection_size $first]!=1} {error "Missing native board synchronizer $name"}
 set_false_path -to $first
}
set fault_flag [get_registers -nowarn {emu|machine|fault_probe|valid_sync[0]}]
if {$tracing && [get_collection_size $fault_flag]!=1} {error "Missing native board synchronizer emu|machine|fault_probe|valid_sync[0]"}
if {[get_collection_size $fault_flag]>0} {set_false_path -to $fault_flag}
# A diagnostic also consumes halt_sync. Native BIOS does not.
set halt_first [get_registers {emu|machine|halt_sync[0]}]
if {[get_collection_size $halt_first]>0} {set_false_path -to $halt_first}
# Menu RAM population: quasi-static, taken only while the machine is in reset.
set ram_first [get_registers {emu|machine|ram_meta[*]}]
if {[get_collection_size $ram_first]!=3} {error "Missing RAM population synchronizer"}
set_false_path -to $ram_first
# The cards of the menu, the same way. Without the sound card its three bits
# have no use.
set cards_first [get_registers {emu|machine|cards_meta[*]}]
if {[get_collection_size $cards_first]==0} {error "Missing fitted cards synchronizer"}
set_false_path -to $cards_first
# Menu floppy protection: quasi-static level into the CPU clock.
set floppy_first [get_registers {emu|machine|floppy_enable_sync[0]}]
if {[get_collection_size $floppy_first]!=1} {error "Missing floppy protection synchronizer"}
set_false_path -to $floppy_first
# Menu protection of the fixed disk: the same, inside the image service.
set fixed_first [get_registers {emu|machine|endpoint|allow_sync[0]}]
if {[get_collection_size $fixed_first]!=1} {error "Missing fixed disk protection synchronizer"}
set_false_path -to $fixed_first
set lock_sources [get_pins {emu|clocks|cpu_pll|general[0].gpll~FRACTIONAL_PLL|lock emu|clocks|video_pll|general[0].gpll~FRACTIONAL_PLL|lock}]
set reset_source [get_registers {emu|reset_sync[1]}]
set start_regs [get_registers {emu|machine|cpu_start[*] emu|machine|video_start[*]}]
if {[get_collection_size $lock_sources]!=2 || [get_collection_size $reset_source]!=1 || [get_collection_size $start_regs]!=6} {error "Missing native reset assertion/release chains"}
set_false_path -from $lock_sources -to $start_regs
set_false_path -from $reset_source -to $start_regs
# Physical SDRAM initialization belongs to PLL lock, not to menu reset.
# Only its asynchronous assertion is excluded; synchronous release stays timed.
set storage_start [get_registers {emu|machine|storage|core|physical_start[*]}]
if {[get_collection_size $storage_start]!=3} {error "Missing physical SDRAM reset release"}
set_false_path -from $lock_sources -to $storage_start
# The BIOS file (pcs286_mister_rom_loader): Gray pointers of a queue between the
# host clock and the memory clock, and its words, which are taken more than two
# memory clocks after they are written. The CRC of the file stays from its last word,
# long before the comparison. The fitter may duplicate payload registers, so their
# counts are minimums; the first synchronizer stages must stay single.
set rom {emu|machine|storage|core|rom.loader}
set host_side [get_registers "${rom}|host_start\[*\]"]
if {[get_collection_size $host_side]!=3} {error "Missing BIOS queue reset release"}
set_false_path -from $lock_sources -to $host_side
set host_clock [get_clocks {emu|clocks|video_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
set memory_clock [get_clocks {emu|clocks|cpu_pll|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}]
if {[get_collection_size $host_clock]!=1 || [get_collection_size $memory_clock]!=1} {error "Missing BIOS queue clocks"}
set words [get_registers "${rom}|queue*"]
if {[get_collection_size $words]<272} {error "Missing BIOS queue words"}
foreach {source destination count delay} [list $host_clock put_sync0 5 10.000 $memory_clock taken_sync0 5 10.000 $words head 17 20.000] {
 set to [get_registers "${rom}|${destination}\[*\]"]
 set found [get_collection_size $to]
 if {$found<$count || ($found>$count && $destination ne "head")} {error "Missing BIOS queue register $destination"}
 set_max_delay $delay -from $source -to $to
 set_false_path -hold -from $source -to $to
}
set from [get_registers "${rom}|expected\[*\]"]
set to [get_registers [list "${rom}|complete*" "${rom}|failed*"]]
if {[get_collection_size $from]<32 || [get_collection_size $to]<2} {error "Missing BIOS comparison"}
set_max_delay 30.000 -from $from -to $to
set_false_path -hold -from $from -to $to
# First-failure payload is held in CPU until menu reset. VIDEO waits for two
# flag synchronizers before sampling it; constrain the held bundle explicitly.
set fault_from [get_registers -nowarn {emu|machine|fault_probe|fault_hold[*]}]
set fault_to [get_registers -nowarn {emu|machine|fault_probe|fault_payload[*]}]
if {$tracing && ([get_collection_size $fault_from]==0 || [get_collection_size $fault_to]==0)} {error "Missing first-failure payload"}
if {[get_collection_size $fault_from]>0 && [get_collection_size $fault_to]>0} {
 set_max_delay 30.000 -from $fault_from -to $fault_to
 set_false_path -hold -from $fault_from -to $fault_to
}
set reset_sources [get_registers {emu|machine|cpu_start[2] emu|machine|video_start[2]}]
set release_stages [get_registers {emu|machine|vga_crossing|src_release[*] emu|machine|vga_crossing|dst_release[*] emu|machine|ram_crossing|src_release[*] emu|machine|ram_crossing|dst_release[*]
 emu|machine|storage|memory_start[*]}]
if {[get_collection_size $reset_sources]!=2 || [get_collection_size $release_stages]!=11} {error "Missing native reset crossing endpoints"}
set_false_path -from $reset_sources -to $release_stages

# HPS stays in the native VIDEO domain, as in PCS86. Keyboard and disk
# clients cross to CPU48 through acknowledged transports, never a clock cut.
set key_prefix {emu|keyboard_input|crossing|transfer}
foreach stage {request_sync response_sync src_up_sync dst_up_sync} {
 set first [get_registers "${key_prefix}|${stage}\[0\]"]
 if {[get_collection_size $first]!=1} {error "Missing keyboard CDC control $stage"}
 set_false_path -to $first
}
set key_from [get_registers "${key_prefix}|request_hold\[*\]"]
set key_to [get_registers "${key_prefix}|request_capture\[*\]"]
if {[get_collection_size $key_from]==0 || [get_collection_size $key_to]==0} {error "Missing keyboard byte payload"}
set_max_delay 30.000 -from $key_from -to $key_to
set_false_path -hold -from $key_from -to $key_to
# Keyboard response data/error are constants; only its acknowledgement toggles.
set key_release [get_registers "${key_prefix}|src_release\[*\] ${key_prefix}|dst_release\[*\]"]
if {[get_collection_size $key_release]!=4} {error "Missing keyboard reset release"}
set_false_path -from $lock_sources -to $key_release
set_false_path -from $reset_source -to $key_release
set host_release [get_registers {emu|keyboard_input|host_release[*]}]
set host_video_release [get_registers {emu|machine|host_video_reset_sync[*]}]
if {[get_collection_size $host_release]!=2 || [get_collection_size $host_video_release]!=2} {error "Missing host-domain reset release"}
set_false_path -from $lock_sources -to $host_release
set_false_path -from $reset_source -to $host_release
set_false_path -from $reset_source -to $host_video_release
# Host mouse: the toggle crosses through two registers; the held packet is
# unchanged from the toggle until well after its capture (pcs286_mister_mouse).
set mouse_first [get_registers {emu|mouse_input|toggle_sync[0]}]
if {[get_collection_size $mouse_first]!=1} {error "Missing mouse toggle synchronizer"}
set_false_path -to $mouse_first
set mouse_from [get_registers {emu|mouse_input|packet_hold[*]}]
set mouse_to [get_registers {emu|mouse_input|event_buttons[*] emu|mouse_input|event_dx[*] emu|mouse_input|event_dy[*]}]
if {[get_collection_size $mouse_from]==0 || [get_collection_size $mouse_to]==0} {error "Missing mouse packet payload"}
set_max_delay 30.000 -from $mouse_from -to $mouse_to
set_false_path -hold -from $mouse_from -to $mouse_to
# The MiSTer's date and time: the same crossing (pcs286_mister_host_time).
set time_first [get_registers {emu|board_time|toggle_sync[0]}]
if {[get_collection_size $time_first]!=1} {error "Missing host time toggle synchronizer"}
set_false_path -to $time_first
set time_from [get_registers {emu|board_time|packet_hold[*]}]
set time_to [get_registers {emu|board_time|data[*]}]
if {[get_collection_size $time_from]==0 || [get_collection_size $time_to]==0} {error "Missing host time payload"}
set_max_delay 30.000 -from $time_from -to $time_to
set_false_path -hold -from $time_from -to $time_to
foreach name {{emu|keyboard_input|ready_sync[0]} {emu|machine|endpoint|fault_sync[0]}} {
 set first [get_registers $name]
 if {[get_collection_size $first]!=1} {error "Missing platform status synchronizer $name"}
 set_false_path -to $first
}
foreach unit {0 1 2} {
 set prefix [format {emu|machine|endpoint|images|fabric|slot[%d].mailbox} $unit]
 foreach stage {request_sync response_sync ack_sync service_up_sync mount_sync mount_ack_sync} {
  set first [get_registers "${prefix}|${stage}\[0\]"]
  if {[get_collection_size $first]!=1} {error "Missing media CDC control unit$unit/$stage"}
  set_false_path -to $first
 }
 foreach {source destination} {request_hold request_capture response_hold s_rsp_error} {
  set from [get_registers "${prefix}|${source}\[*\]"]
  set to [get_registers "${prefix}|${destination}\[*\]"]
  if {[get_collection_size $from]==0 || [get_collection_size $to]==0} {error "Missing media bundled endpoint unit$unit/$source"}
  set_max_delay 30.000 -from $from -to $to
  set_false_path -hold -from $from -to $to
 }
 set from [get_registers "${prefix}|mount_hold\[*\]"]
 set to [get_registers [list "${prefix}|s_mount_present" "${prefix}|s_mount_writable" "${prefix}|s_mount_sectors\[*\]" "${prefix}|s_mount_epoch\[*\]"]]
 if {[get_collection_size $from]==0 || [get_collection_size $to]==0} {error "Missing media mount snapshot unit$unit"}
 set_max_delay 30.000 -from $from -to $to
 set_false_path -hold -from $from -to $to
 set release [get_registers "${prefix}|client_release\[*\] ${prefix}|service_release\[*\]"]
 if {[get_collection_size $release]!=4} {error "Missing media reset release unit$unit"}
 set_false_path -from $lock_sources -to $release
}

# Regular presentation is a separate clock domain. Keep the existing CPU,
# memory and HPS timing requirements and constrain its CDC explicitly.
source pcs286_regular.sdc
pcs286_regular_constraints {emu|machine|regular.domain} {emu|clocks|video_pll|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}
# The device-specific wrapper exposes the same lock on raw and return ports;
# Quartus merges clock_probe_sync1[5] into [4]. Seven physical bits retain the
# eight logical trace fields; verify the documented alias, not an absent FF.
foreach {pattern count} {{emu|display_flags1[*]} 6 {emu|selected_sync[0]} 1 {emu|frame_sync[0]} 1} {
 set first [get_registers $pattern]
 if {[get_collection_size $first]!=$count} {error "Missing regular-video board status synchronizer $pattern"}
 set_false_path -to $first
}
set clock_probe [get_registers -nowarn {emu|machine|clock_probe_sync1[*]}]
if {$tracing && [get_collection_size $clock_probe]!=7} {error "Missing regular-video board status synchronizer emu|machine|clock_probe_sync1[*]"}
if {[get_collection_size $clock_probe]>0} {set_false_path -to $clock_probe}
# Clock class is held throughout reset/settle before startup is released.
set mode [pcs286_regular_mode {emu|machine|regular.domain}]
set standby [get_registers {emu|startup_video|*}]
if {[get_collection_size $standby]==0} {error "Missing regular-video standby mode bundle"}
set_max_delay 30.000 -from $mode -to $standby
set_false_path -hold -from $mode -to $standby
# The framework's independent HDMI/audio/HPS clock groups also apply to the
# new presentation clocks. No CPU/service domain is part of these cuts.
set presentation [get_clocks {pcs286_pixel25 pcs286_pixel28}]
if {[get_collection_size $presentation]!=2} {error "Missing regular-video clock group"}
set_clock_groups -exclusive -group $presentation \
 -group [get_clocks {pll_hdmi|pll_hdmi_inst|altera_pll_i|*[0].*|divclk}] \
 -group [get_clocks {pll_audio|pll_audio_inst|altera_pll_i|*[0].*|divclk}] \
 -group [get_clocks {spi_sck}] -group [get_clocks {hdmi_sck}] \
 -group [get_clocks {*|h2f_user0_clk}] \
 -group [get_clocks {FPGA_CLK1_50}] -group [get_clocks {FPGA_CLK2_50}] -group [get_clocks {FPGA_CLK3_50}]
source pcs286_framework.sdc
# The 80286 (vendor/palim286, its rtl/palim286.sdc): every processor register
# updates only on the processor clock enable, which the board gives at most
# every fourth CPU clock (CE_RATIO 4 of pcs286_palim286 in pcs286_system).
# Register to register paths of the processor are multicycle; its ports and
# the enable spacing check keep one clock.
set palim286_ce_ratio 4
foreach palim286_path {{emu|machine|system|cpu|} {emu:emu|pcs286_mister_machine:machine|pcs286_system:system|pcs286_palim286:cpu|}} {
 source inputs/Palim286/rtl/palim286.sdc
 # the path where the bus unit's registers are (the sequencer registers of the
 # wrapper, ia_*, can match under a shorter name)
 if {[get_collection_size [get_registers -nowarn "${palim286_path}palim286_bus:u_bus|*"]]>0} break
}
foreach palim286_unit {palim286_bus:u_bus palim286_decode:u_iu palim286_exec:u_eu} {
 if {[get_collection_size [get_registers -nowarn "${palim286_path}${palim286_unit}|*"]]==0} {error "Missing palim286 processor registers $palim286_unit"}
}
