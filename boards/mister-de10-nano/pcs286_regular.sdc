# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Counted-clock presentation: only first-stage CDC and asynchronous reset pins
# are excluded. Gray and held pixel payloads retain explicit routing bounds.
proc pcs286_regular_mode {prefix} {
 set all [get_registers "${prefix}|master|mode\[*\]"]
 set count 0
 # Quartus may duplicate a physical FF after fitting. Require both logical
 # bits and constrain every copy; an exact count of two is only pre-fit.
 foreach bit {0 1} {
  set copies [get_registers "${prefix}|master|mode\[$bit\]"]
  if {[get_collection_size $copies]==0} {error "Missing regular-video mode bit $bit"}
  incr count [get_collection_size $copies]
 }
 if {$count!=[get_collection_size $all]} {error "Missing regular-video mode bundle"}
 return $all
}
proc pcs286_regular_gray {prefix stem} {
 set all [get_registers "${prefix}|${stem}\[*\]"]
 set count 0
 # Physical synthesis can duplicate a Gray producer bit. Require every
 # logical bit and constrain all its physical copies, as for the held mode.
 foreach bit {0 1 2 3 4 5} {
  set copies [get_registers "${prefix}|${stem}\[$bit\]"]
  if {[get_collection_size $copies]==0} {error "Missing regular-video Gray bit $stem/$bit"}
  incr count [get_collection_size $copies]
 }
 if {$count!=[get_collection_size $all]} {error "Missing regular-video Gray crossing $stem"}
 return $all
}
proc pcs286_regular_constraints {prefix service_pin} {
 set pixel_pin "${prefix}|master|clocks|pixel25_pll|cyclonev_pll|counter\[0\].output_counter|divclk"
 set p25 [get_pins $pixel_pin]
 set p28 [get_pins $service_pin]
 if {[get_collection_size $p25]!=1 || [get_collection_size $p28]!=1} {error "Missing regular-video PLL clock"}
 # Reconfigured PLL: one physical output, two exclusive operating periods.
 # Counter ratios are checked independently by the management-bus test.
 set initial [get_clocks $pixel_pin]
 if {[get_collection_size $initial]!=1} {error "Missing regular-video initial PLL clock"}
 remove_clock $initial
 create_clock -name pcs286_pixel25 -period 39.7241379310 $p25
 create_clock -name pcs286_pixel28 -period 35.3103448276 -add $p25
 set_clock_groups -physically_exclusive -group [get_clocks pcs286_pixel25] -group [get_clocks pcs286_pixel28]
 # Every Gray bit must arrive within one fastest source period (35.310ns).
 # Hold is inapplicable across asynchronous clocks; FF1 -> FF2 stays timed.
 foreach {producer consumer} {master|gray master|gray_sync1 transport|write_gray transport|write_sync1 transport|read_gray transport|read_sync1} {
  set from [pcs286_regular_gray $prefix $producer]
  set to [pcs286_regular_gray $prefix $consumer]
  set_max_delay 30.000 -from $from -to $to
  # Quartus suppresses skew analysis even for hold-only false paths. The
  # separate post-fit skew pass retains the same max-delay constraints but
  # removes only these hold exceptions, then checks the complete Gray buses.
  if {[info exists ::pcs286_measure_gray_skew] && $::pcs286_measure_gray_skew} {
   set_max_skew -from $from -to $to 30.000
  } else {set_false_path -hold -from $from -to $to}
 }
 # FIFO storage is held until its Gray write pointer crosses two registers.
 # The mapped 32x19 register array is bounded independently of clock phase.
 set pixels [get_registers "${prefix}|transport|pixels*"]
 set output [get_registers [list "${prefix}|transport|destination_hs" "${prefix}|transport|destination_vs" "${prefix}|transport|destination_de" "${prefix}|transport|destination_rgb\[*\]"]]
 if {[get_collection_size $pixels]!=608 || [get_collection_size $output]!=19} {error "Missing regular-video held pixel payload"}
 set_max_delay 30.000 -from $pixels -to $output
 set_false_path -hold -from $pixels -to $output
 # The PLL lock output is asynchronous: its only data use is the first stage
 # of control|lock_sync, on the reference clock.
 foreach pattern {{master|lock_sync[0]} {master|clock_fault_sync[0]} {master|clocks|control|request_sync[0]} {master|clocks|control|lock_sync[0]} {fault_sync[0]}} {
  set first [get_registers "${prefix}|${pattern}"]
  if {[get_collection_size $first]!=1} {error "Missing regular-video status synchronizer $pattern"}
  set_false_path -to $first
 }
 # Asynchronous assertion is intentionally accepted only on reset pins.
 # Data paths between the release stages remain constrained.
 foreach pattern {{master|release_pixel[*]|clrn} {transport|source_release[*]|clrn} {transport|destination_release[*]|clrn} {master|clocks|control|release_sync[*]|clrn}} {
  set reset [get_pins "${prefix}|${pattern}"]
  if {[get_collection_size $reset]!=2} {error "Missing regular-video reset release $pattern"}
  set_false_path -to $reset
 }
 # PLL-lock assertion resets these service controls. A 32-cycle settle interval
 # fences the output counter/FIFO before their synchronized release.
 foreach pattern {{master|lock_sync[*]|clrn} {master|clock_fault_sync[*]|clrn} {master|mode[*]|clrn} {master|run|clrn} {master|settle[*]|clrn} {fault_sync[*]|clrn} {service_fault|clrn}} {
  set reset [get_pins "${prefix}|${pattern}"]
  if {[get_collection_size $reset]==0} {error "Missing regular-video PLL control reset $pattern"}
  set_false_path -to $reset
 }
 # Mode bits are held for 32 service cycles while the destination is reset.
 # Retain a routing bound for the destination divider rather than a clock cut.
 set mode [pcs286_regular_mode $prefix]
 set phase [get_registers "${prefix}|transport|phase\[*\]"]
 set targets [get_registers "${prefix}|transport|*"]
 if {[get_collection_size $phase]!=1 || [get_collection_size $targets]<608} {error "Missing regular-video mode bundle"}
 set_max_delay 30.000 -from $mode -to $targets
 set_false_path -hold -from $mode -to $targets
 derive_clock_uncertainty
}
