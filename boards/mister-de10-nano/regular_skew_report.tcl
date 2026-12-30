# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Independent physical skew check: only the Gray hold exclusions are omitted.
# Setup/hold/recovery/removal acceptance uses the normal timing_report.tcl.
package require ::quartus::sta
project_open PCS286
create_timing_netlist
set conditions {}
foreach_in_collection op [get_available_operating_conditions] {lappend conditions $op}
delete_timing_netlist
set ::pcs286_measure_gray_skew 1
set corner 0
foreach op $conditions {
 create_timing_netlist $op
 read_sdc
 update_timing_netlist
 report_max_skew -npaths 20 -file output_files/regular-skew-c$corner.rpt
 delete_timing_netlist
 incr corner
}
project_close
if {$corner!=4} {error "Missing regular-video skew operating corners"}
puts "REGULAR SKEW REPORTS $corner"
