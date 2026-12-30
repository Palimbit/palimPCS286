// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Presentation clock only.
`timescale 1ns/1fs
module pcs286_mister_pixel_pll #(parameter real SIM_PPM=0.0)(
 input wire ref_clk,service_clk,reset_n,select_28,
 output wire pixel_clk,locked,config_fault,output wire [7:0] clock_debug
);
 wire raw_locked,waitrequest,write,active_28,interface_locked,recovery_reset,released;
 // Reset of the PLL and of its management block: asserted with reset_n,
 // released on ref_clk (pcs286_mister_pll_control), and during recovery.
 wire peripheral_reset_n=released&&!recovery_reset;
 wire [5:0] address;wire [31:0] writedata;
 pcs286_mister_pll_control control(.clk(ref_clk),.reset_n(reset_n),.select_28(select_28),
  .pll_locked(raw_locked),.waitrequest(waitrequest),.write(write),.address(address),.writedata(writedata),
  .ready(locked),.fault(config_fault),.active_28(active_28),.recovery_reset(recovery_reset),.released(released));
 // Passive service-side trace: address low bits, raw/returned lock, transfer,
 // waitrequest, qualified ready and fault held until recovery. Never gates operation.
 assign clock_debug={address[1:0],raw_locked,interface_locked,write,waitrequest,locked,config_fault};
`ifdef PCS286_MISTER_SIM
 // Management/lock contract, not analogue PLL simulation. One output changes
 // rate only while unqualified; all clients remain reset until reacquisition.
 // The 28.320312 MHz rate is modelled by service_clk, which runs at that rate.
 reg c=0;real ppm=SIM_PPM;
 initial if($value$plusargs("pixel_ppm=%f",ppm))begin end
 always #(19.862068965517*(1.0-ppm/1000000.0))c=~c; // 25.173611 MHz = 50*145/(8*36)
 reg simulated_28=0,pending_28=0,sim_lock=0,busy=1;
 integer delay_cycles=50000;reg [31:0] c_value=0;
 assign raw_locked=sim_lock;assign waitrequest=busy;
 assign interface_locked=sim_lock;
 assign pixel_clk=simulated_28?service_clk:c;
 always @(posedge ref_clk or negedge peripheral_reset_n)
  if(!peripheral_reset_n)begin delay_cycles<=50000;sim_lock<=0;busy<=1;simulated_28<=0;pending_28<=0;c_value<=0;end
  else begin
   if(delay_cycles>0)begin
    delay_cycles<=delay_cycles-1;
    if(delay_cycles==1)begin sim_lock<=1;busy<=0;simulated_28<=pending_28;end
   end
   if(write&&!waitrequest)case(address)
    0:if(writedata!=0)$fatal(1,"PLL management mode");
    5:c_value<=writedata;
    2:begin
     // The loop (N=8, M=145) is fixed; only the output divider is written.
     if(c_value!=32'h1212&&c_value!=32'h1010)$fatal(1,"Invalid PLL output divider");
     pending_28<=c_value==32'h1010;busy<=1;sim_lock<=0;delay_cycles<=50000;
    end
    default:$fatal(1,"Unexpected PLL management register");
   endcase
  end
`else
 // A raw PLL output is required by MiSTer's HDMI/VGA clock-select blocks.
 // Reconfigure its counters rather than cascading a second clock selector.
 wire [63:0] to_pll,from_pll;
 assign interface_locked=from_pll[16];
 // Integer-N loop shared by both crystal rates: 50 MHz /8 *145 = 906.25 MHz
 // VCO. 28.322 MHz is 9/8 of 25.175 MHz, so one loop serves both: C0=36 gives
 // 25.173611 MHz (-55 ppm from 25.175), C0=32 gives 28.320312 MHz (-60 ppm
 // from 28.322), the service rate. No delta-sigma modulation and no loop
 // change at run time.
 altera_pll #(.fractional_vco_multiplier("false"),.reference_clock_frequency("50.0 MHz"),
  .pll_fractional_cout(32),.pll_dsm_out_sel("1st_order"),
  .operation_mode("direct"),.number_of_clocks(1),.output_clock_frequency0("25.173611 MHz"),
  .phase_shift0("0 ps"),.duty_cycle0(50),
  // Device-specific reconfiguration needs explicit physical counters:
  // M=145 (73+72, odd), N=8 (4+4), C0=36 (18+18). Charge pump and loop
  // filter settings as for Quartus 21.1's integer 956.25 MHz loop (M=153).
  .pll_type("Cyclone V"),.pll_subtype("Reconfigurable"),
  .m_cnt_hi_div(73),.m_cnt_lo_div(72),.n_cnt_hi_div(4),.n_cnt_lo_div(4),
  .m_cnt_bypass_en("false"),.n_cnt_bypass_en("false"),
  .m_cnt_odd_div_duty_en("true"),.n_cnt_odd_div_duty_en("false"),
  .c_cnt_hi_div0(18),.c_cnt_lo_div0(18),.c_cnt_bypass_en0("false"),.c_cnt_odd_div_duty_en0("false"),
  .pll_vco_div(1),.pll_cp_current(20),.pll_bwctrl(12000),
  .pll_output_clk_frequency("906.25 MHz"),.pll_fractional_division("1")) pixel25_pll(
  .refclk(ref_clk),.rst(!peripheral_reset_n),.fbclk(1'b0),.fboutclk(),.outclk(pixel_clk),.locked(raw_locked),
  .reconfig_to_pll(to_pll),.reconfig_from_pll(from_pll));
 // Existing, pinned MiSTer vendor IP; no vendor source is copied into Git.
 // The management word names output counter 0 by its logical number. The
 // fitter chooses the physical counter of the PLL for it, and it sets the
 // counter-select tables of this block (altera_pll_reconfig_top) to match.
 pll_cfg configuration(.mgmt_clk(ref_clk),.mgmt_reset(!peripheral_reset_n),.mgmt_waitrequest(waitrequest),
  .mgmt_read(1'b0),.mgmt_readdata(),.mgmt_write(write),.mgmt_address(address),.mgmt_writedata(writedata),
  .reconfig_to_pll(to_pll),.reconfig_from_pll(from_pll));
`endif
endmodule
