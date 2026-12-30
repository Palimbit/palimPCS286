// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Two native Cyclone V PLL domains.
// The CPU PLL also supplies the memory clock (2x CPU, edge aligned) and its
// phase-shifted copy for the SDRAM pin. The service PLL gives 28.320312 MHz
// (50 MHz /8 x145 = 906.25 MHz VCO, /32, integer N) for the host side and the
// video controller: the rate of the 28.322 MHz crystal in the pixel PLL,
// which the controller follows at one dot per cycle.
`timescale 1ns/1ps
module pcs286_mister_clocks(input wire clk_50m,
 output wire cpu_clk,mem_clk,video_clk,dram_clk,cpu_locked,video_locked);
`ifdef PCS286_MISTER_SIM
 reg c=0,m=0,d=0,v=0,locked=0;integer edges=0;
 // One process and blocking assignments: coincident CPU and memory edges
 // are a single event, as they are for two outputs of one PLL.
 always #5.208333 begin m=~m;if(m)c=~c;end
 // SDRAM pin clock: the memory clock delayed by the PLL phase shift (6.771
 // ns) plus 2.739 ns, the nominal difference between the clock path to its
 // pad and the command path to theirs. Pads are ideal in this model, so it
 // checks the protocol and the capture edge, not pad timing: that is the
 // static analysis of the fit, which the phase was chosen from.
 initial begin #(5.208333+9.510);d=1;forever #5.208333 d=~d;end
 always #17.655172 v=~v;
 always @(posedge clk_50m)if(edges<20)edges<=edges+1;else locked<=1;
 assign cpu_clk=c;assign mem_clk=m;assign video_clk=v;assign dram_clk=d;
 assign cpu_locked=locked;assign video_locked=locked;
`else
 // Keep the same 50 MHz oscillator and CPU ratio. The always-on global
 // reference lets Quartus place this PLL outside the native-video quadrant.
 // No clock selection or fabric-generated clock enters the CPU reference.
 wire cpu_reference;
 altclkctrl #(.clock_type("Global Clock"),.intended_device_family("Cyclone V"),
  .number_of_clocks(1),.ena_register_mode("none"),.implement_in_les("OFF")) cpu_reference_buffer(
  .inclk(clk_50m),.clkselect(1'b0),.ena(1'b1),.outclk(cpu_reference));
 altera_pll #(.fractional_vco_multiplier("false"),.reference_clock_frequency("50.0 MHz"),
  .operation_mode("direct"),.number_of_clocks(3),.output_clock_frequency0("48.000000 MHz"),
  .output_clock_frequency1("96.000000 MHz"),.output_clock_frequency2("96.000000 MHz"),
  // 6771 ps is 26 VCO/8 steps at 480 MHz. The pin clock itself arrives about
  // 3 to 6 ns after its PLL output, so at the SDRAM the edge falls late in
  // the fabric cycle: commands from the pad registers meet setup and hold
  // there, and the first CL2 beat is captured three fabric edges after the
  // READ register plus the CAS latency. Chosen from fitted pad timing: two
  // fits put the read window's centre here (see pcs286.sdc).
  .phase_shift0("0 ps"),.phase_shift1("0 ps"),.phase_shift2("6771 ps"),
  .duty_cycle0(50),.duty_cycle1(50),.duty_cycle2(50),.pll_type("General"),.pll_subtype("General")) cpu_pll(
  .refclk(cpu_reference),.rst(1'b0),.fbclk(1'b0),.fboutclk(),.outclk({dram_clk,mem_clk,cpu_clk}),.locked(cpu_locked));
 altera_pll #(.fractional_vco_multiplier("false"),.reference_clock_frequency("50.0 MHz"),
  .operation_mode("direct"),.number_of_clocks(1),.output_clock_frequency0("28.320312 MHz"),
  .phase_shift0("0 ps"),.duty_cycle0(50),.pll_type("General"),.pll_subtype("General")) video_pll(
  .refclk(clk_50m),.rst(1'b0),.fbclk(1'b0),.fboutclk(),.outclk(video_clk),.locked(video_locked));
`endif
endmodule
