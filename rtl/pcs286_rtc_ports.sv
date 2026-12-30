// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit)
// Real-time clock of the PCS 286 board: the Dallas DS1287 module
// (palim_ds1287 of palimPCPeripherals) at ports 70h and 71h. See
// docs/ds1287-integration.md. No timescale, as palim_ds1287.
// - I/O: one byte access per access pulse. A write of 70h is the address
//   cycle (AS): the module latches AD0-AD5, so indexes 40h-7Fh reach bytes
//   00h-3Fh again. Bit 7 of that write is the NMI mask of the HT101A, kept
//   outside this module. A read or write of 71h is the data cycle. The board
//   has no read path at 70h: a guest read there is refused (error 1) and the
//   caller applies its open-bus policy.
// - The read data and error are combinational in the access clock; the
//   module acts at the end of that clock.
// - debug_access reads without side effects: 70h returns the NMI mask and
//   the latched address, 71h the addressed byte from the module's image
//   port. A debug write is refused (error 2).
// - IRQ~ of the module drives IRQ8, asserted high here. reset drives RESET~.
// - tick is the module's internal 32.768 kHz crystal.
module pcs286_rtc_ports(input wire clk,reset,tick,access,writing,debug_access,
 input wire [15:0] port,input wire [7:0] wdata,
 // NMI mask of the HT101A (palim_ht101a_nmi_mask), only shown by the debug read of 70h.
 input wire nmi_mask,
 output reg [7:0] rdata,output reg [1:0] error,output wire irq8);
 wire index_port=port==16'h70,data_port=port==16'h71;
 wire [7:0] ad_out,image_data;wire [5:0] address;
 always @*begin
  rdata=0;error=0;
  if(!index_port&&!data_port)error=1;
  else if(writing)begin if(debug_access)error=2;end
  else if(index_port)begin if(debug_access)rdata={nmi_mask,1'b0,address};else error=1;end
  else rdata=debug_access?image_data:ad_out;
 end
 wire cycle=access&&error==0&&!debug_access;
 palim_ds1287 rtc(.clk(clk),.reset(reset),.tick32768(tick),
  .as_strobe(cycle&&writing&&index_port),.rd_strobe(cycle&&!writing&&data_port),.wr_strobe(cycle&&writing&&data_port),
  .ad_in(wdata),.ad_out(ad_out),.image_address(address),.image_data(image_data),
  .irq(irq8),.uip(),.sqw(),.address(address),.busy());
endmodule
