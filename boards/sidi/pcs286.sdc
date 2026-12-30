# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit).
# Timing of pcs286_sidi_top on the SiDi board. The pin budgets are those of
# the other Palimbit SiDi cores; none has been measured with this one.
create_clock -name osc27 -period 37.037037 [get_ports CLOCK_27]
create_clock -name spi -period 41.666667 [get_ports SPI_SCK]
derive_pll_clocks
derive_clock_uncertainty
set sys [get_clocks {*|system_pll|auto_generated|pll1|clk[0]}]
set cpu [get_clocks {*|system_pll|auto_generated|pll1|clk[2]}]
set dot28 [get_clocks {*|dot_pll|auto_generated|pll1|clk[0]}]
set dot25 [get_clocks {*|dot_pll|auto_generated|pll1|clk[1]}]
foreach c [list $sys $cpu $dot28 $dot25] {
 if {[get_collection_size $c]!=1} {error "PLL clock missing"}
}
# One dot clock at a time reaches the picture.
set_clock_groups -exclusive -group $dot28 -group $dot25
set mark [get_clocks -nowarn {*|system_pll|auto_generated|pll1|clk[3]}]

# ---- The processor: 96 MHz, one enable every eight clocks (pcs286_system,
# cpu_clk). The enable falls on a clk edge. Its registers take the inputs
# only at the enable, two cpu_clk periods after clk changed them; reset and
# the enable itself are cpu_clk registers. The outputs of the bus unit change
# at the enable, two periods before the next clk edge; the others keep one.
set palim286_ce_ratio 8
set palim286_share 1
set palim286_path "pcs286_sidi_machine:machine|pcs286_system:system|pcs286_palim286:cpu|"
source [file join [file dirname [info script]] ../../vendor/palim286/rtl/palim286.sdc]
set inside [get_registers "${palim286_path}*"]
if {[get_clock_info -period $cpu] > 10.0} {
set_multicycle_path -setup -end -from $sys -to $inside 2
set_multicycle_path -hold -end -from $sys -to $inside 1
# Some registers are written at other clocks too. Those that take the inputs
# do so through the enable alone; the rest do not, and keep one period.
foreach x {p1_v* p1_go* dv* sh_ph* la_on* cs_b* cs_l* es_a* ds_a*} {
 set other [get_registers -nowarn "${palim286_path}palim286_exec:u_eu|$x"]
 if {[get_collection_size $other]>0} {
  set_multicycle_path -setup -end -from $sys -to $other 1
  set_multicycle_path -hold -end -from $sys -to $other 0
 }
}
set outputs [get_registers "${palim286_path}palim286_bus:u_bus|*"]
foreach x {ia_* retired_count_o*} {
 set outputs [add_to_collection $outputs [get_registers -nowarn "${palim286_path}$x"]]
}
set_multicycle_path -setup -start -from $outputs -to $sys 2
set_multicycle_path -hold -start -from $outputs -to $sys 1
} else {
 # PCS286_SIDI_CPU_16: eight periods of 7.8 ns in three of clk. The processor
 # takes the board at the common edge, a clk period after its last change; the
 # enable and the reset are taken at the seventh, 13 ns after it. What the bus
 # unit gives changes at the common edge, a clk period before clk takes it.
 set_max_delay -from $sys -to $cpu 7.7
 set_min_delay -from $sys -to $cpu 0.0
 set_max_delay -from $sys -to $inside 20.7
 set_min_delay -from $sys -to $inside 0.0
 set taken [get_registers {*|pcs286_system:system|enable *|pcs286_system:system|running}]
 set_max_delay -from $sys -to $taken 12.9
 set_min_delay -from $sys -to $taken 0.0
 set outputs [get_registers "${palim286_path}palim286_bus:u_bus|*"]
 foreach x {ia_* retired_count_o*} {
  set outputs [add_to_collection $outputs [get_registers -nowarn "${palim286_path}$x"]]
 }
 set_max_delay -from $cpu -to $sys 7.7
 set_min_delay -from $cpu -to $sys 0.0
 set_max_delay -from $outputs -to $sys 20.7
 set_min_delay -from $outputs -to $sys 0.0
}

# ---- Crossings. Requests, acknowledgements and Gray pointers go through two
# registers; what they announce is held until the answer. The limit keeps
# all of it below the two periods the synchroniser takes. The clocks have no
# fixed phase, so there is no hold to meet.
set domains [list [add_to_collection [add_to_collection $sys $cpu] $mark] [add_to_collection $dot28 $dot25] [get_clocks spi]]
for {set i 0} {$i<3} {incr i} {
 for {set j 0} {$j<3} {incr j} {
  if {$i!=$j} {
   set_max_delay -from [lindex $domains $i] -to [lindex $domains $j] 20.0
   set_min_delay -from [lindex $domains $i] -to [lindex $domains $j] -20.0
  }
 }
}

# ---- SDRAM: MT48LC16M16A2-75, CAS 2, and the board's flight allowances.
create_generated_clock -name sdram_pin -source [get_pins {clocks|system_pll|auto_generated|pll1|clk[1]}] -divide_by 1 [get_ports SDRAM_CLK]
set dram_out [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_nCS SDRAM_nRAS SDRAM_nCAS SDRAM_nWE SDRAM_DQML SDRAM_DQMH SDRAM_DQ[*]}]
set_input_delay -clock sdram_pin -max 6.6 [get_ports {SDRAM_DQ[*]}]
set_input_delay -clock sdram_pin -min 1.8 [get_ports {SDRAM_DQ[*]}]
set_output_delay -clock sdram_pin -max 2.0 $dram_out
set_output_delay -clock sdram_pin -min -1.3 $dram_out

# ---- Picture, sound, serial port, LED.
set vga [get_ports {VGA_R[*] VGA_G[*] VGA_B[*] VGA_HS VGA_VS}]
foreach_in_collection c [add_to_collection $dot28 $dot25] {
 set_output_delay -add_delay -clock $c -max 2.0 $vga
 set_output_delay -add_delay -clock $c -min 0.0 $vga
}
# The LED shows a level that lasts; no edge of it is timed.
set_false_path -to [get_ports LED]
set_output_delay -clock $sys -max 2.0 [get_ports {AUDIO_L AUDIO_R UART_TXD}]
set_output_delay -clock $sys -min 0.0 [get_ports {AUDIO_L AUDIO_R UART_TXD}]
set_input_delay -clock $sys 0.0 [get_ports UART_RXD]

# ---- SPI from the microcontroller, modes 0 and 3.
set_input_delay -clock spi -clock_fall -max 2.5 [get_ports SPI_DI]
set_input_delay -clock spi -clock_fall -min -0.5 [get_ports SPI_DI]
set_output_delay -clock spi -clock_fall -max 0.0 [get_ports SPI_DO]
set_output_delay -clock spi -clock_fall -min 0.0 [get_ports SPI_DO]
# From the SPI_SCK pin to the SPI_DO pin, the clock's way to the output register
# included: without it Quartus takes a long wire for that clock.
set spi_tx [get_registers {*storage|*spi|tx_bit}]
if {[get_collection_size $spi_tx]!=1} {error "SPI_DO register not found"}
set_max_delay -from $spi_tx -to [get_ports SPI_DO] 5.600
set_input_delay -clock spi -max 2.0 [get_ports {SPI_SS2 SPI_SS3 CONF_DATA0}]
set_input_delay -clock spi -min 0.0 [get_ports {SPI_SS2 SPI_SS3 CONF_DATA0}]
# The select comes at least 83 ns before the first clock.
set_max_delay -from [get_ports {SPI_SS2 SPI_SS3 CONF_DATA0}] -to [get_ports SPI_DO] 45.8
