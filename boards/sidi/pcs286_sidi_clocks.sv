// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Clocks of the SiDi board from its 27 MHz oscillator, integer dividers only:
// - clk 48 MHz (27 x 16 / 9), the same clock 7.6 ns later for the SDRAM
//   pin (its output delay takes it to about half a period), and cpu_clk
//   96 MHz (27 x 32 / 9) in phase with clk;
// - the two dot clocks the PVGA1A selects: 28.35 MHz (27 x 21 / 20, for the
//   28.322 MHz crystal) and 25.2 MHz (27 x 14 / 15, for 25.175 MHz), both
//   0.1 % fast. A global clock multiplexer passes one of them to video_clk;
//   it changes over while the clock is stopped.
`timescale 1ns/1ps
// With PCS286_SIDI_CPU_16 (an experiment): clk 48.09 MHz (27 x 57 / 32),
// cpu_clk 128.25 MHz (27 x 19 / 4), eight cycles of it in three of clk, and
// cpu_mark changing at every edge the two have in common (16.03 MHz).
module pcs286_sidi_clocks(input wire clock_27,select_25,output wire clk,cpu_clk,
`ifdef PCS286_SIDI_CPU_16
 output reg cpu_mark,
`endif
 output wire sdram_clk,video_clk,locked);
`ifdef PCS286_SIDI_CPU_16
 localparam integer CPU_MUL=19,CPU_DIV=4,SYS_MUL=57,SYS_DIV=32;
 initial cpu_mark=0;
 always @(posedge a[3])cpu_mark<=!cpu_mark;
`else
 localparam integer CPU_MUL=32,CPU_DIV=9,SYS_MUL=16,SYS_DIV=9;
`endif
 wire [4:0] a,b;wire lock_a,lock_b;assign locked=lock_a&&lock_b;assign clk=a[0];assign sdram_clk=a[1];assign cpu_clk=a[2];
 altpll #(.intended_device_family("Cyclone IV E"),.inclk0_input_frequency(37037),.operation_mode("NORMAL"),.compensate_clock("CLK0"),
  .pll_type("AUTO"),.width_clock(5),.port_inclk0("PORT_USED"),.port_clk0("PORT_USED"),.port_clk1("PORT_USED"),.port_clk2("PORT_USED"),
`ifdef PCS286_SIDI_CPU_16
  .port_clk3("PORT_USED"),.clk3_multiply_by(19),.clk3_divide_by(32),.clk3_duty_cycle(50),.clk3_phase_shift("0"),
`endif
  .port_locked("PORT_USED"),
  .clk2_multiply_by(CPU_MUL),.clk2_divide_by(CPU_DIV),.clk2_duty_cycle(50),.clk2_phase_shift("0"),
  .clk0_multiply_by(SYS_MUL),.clk0_divide_by(SYS_DIV),.clk0_duty_cycle(50),.clk0_phase_shift("0"),
  .clk1_multiply_by(SYS_MUL),.clk1_divide_by(SYS_DIV),.clk1_duty_cycle(50),.clk1_phase_shift("7595")) system_pll(
  .inclk({1'b0,clock_27}),.areset(1'b0),.clk(a),.locked(lock_a));
 altpll #(.intended_device_family("Cyclone IV E"),.inclk0_input_frequency(37037),.operation_mode("NORMAL"),.compensate_clock("CLK0"),
  .pll_type("AUTO"),.width_clock(5),.port_inclk0("PORT_USED"),.port_clk0("PORT_USED"),.port_clk1("PORT_USED"),.port_locked("PORT_USED"),
  .clk0_multiply_by(21),.clk0_divide_by(20),.clk0_duty_cycle(50),.clk0_phase_shift("0"),
  .clk1_multiply_by(14),.clk1_divide_by(15),.clk1_duty_cycle(50),.clk1_phase_shift("0")) dot_pll(
  .inclk({1'b0,clock_27}),.areset(1'b0),.clk(b),.locked(lock_b));
 // Stop the clock, change the selection, start it again: each step lasts
 // eight clk periods, more than two periods of either dot clock.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] ask=0,gate28=3,gate25=3;
 reg select=0,enable=1;reg [3:0] wait_count=0;
 always @(posedge clk)begin
  ask<={ask[0],select_25};
  if(wait_count!=0)begin
   wait_count<=wait_count-1'b1;
   if(wait_count==8)select<=!select;
   if(wait_count==1)enable<=1;
  end else if(enable&&ask[1]!=select)begin enable<=0;wait_count<=4'd15;end
 end
 always @(posedge b[0])gate28<={gate28[0],enable};
 always @(posedge b[1])gate25<={gate25[0],enable};
 altclkctrl #(.clock_type("Global Clock"),.intended_device_family("Cyclone IV E"),.ena_register_mode("falling edge")) dot_clock(
  .inclk({b[1:0],2'b00}),.clkselect({1'b1,select}),.ena(select?gate25[1]:gate28[1]),.outclk(video_clk));
endmodule
