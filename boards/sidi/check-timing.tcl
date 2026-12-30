# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# After the fit (tools/build_sidi.py): the worst slack of each kind in the three
# conditions, and the time from the SPI_SCK pin to the SPI_DO pin, the clock's
# way to the output register included. One line each; the tool reads them.
project_open pcs286
create_timing_netlist
read_sdc
set tx [get_registers {*storage|*spi|tx_bit}]
foreach_in_collection op [get_available_operating_conditions] {
 set_operating_conditions $op
 update_timing_netlist
 foreach kind {setup hold recovery removal} {
  foreach_in_collection p [get_timing_paths -$kind -npaths 1] {puts "CHECK $op $kind [get_path_info -slack $p]"}
 }
 foreach_in_collection p [get_timing_paths -setup -from $tx -to [get_ports SPI_DO] -npaths 1 -detail full_path] {
  set pad 0
  foreach_in_collection point [get_path_info -arrival_points $p] {
   if {[string match DDIOOUTCELL_* [get_point_info -location $point]]} {set pad 1}
  }
  puts "CHECK $op SPI_DO [expr {[get_path_info -arrival_time $p]-[get_path_info -launch_time $p]}]"
  puts "CHECK $op SPI_DO_in_pad $pad"
 }
}
project_close
