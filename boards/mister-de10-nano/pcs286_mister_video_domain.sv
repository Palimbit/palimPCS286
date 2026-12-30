// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). No CPU or memory clock switching.
module pcs286_mister_video_domain #(parameter real SIM_PPM=0.0)(
 input wire ref_clk,service_clk,reset_n,input wire [1:0] clock_select,input wire divided,
 input wire raster_ready,source_ce,source_hs,source_vs,source_de,input wire [15:0] source_rgb,
 output wire master_dot,master_ready,pixel_clk,pixel_reset_n,clock_25,
 output wire pixel_ce,hs,vs,de,output wire [15:0] rgb,
 output wire output_ready,output_fault,output_epoch_n,source_epoch_n,
 output reg service_fault=0,output wire [7:0] clock_debug
);
 wire active_divided,master_fault,write_fault,read_fault,write_ready;
 pcs286_mister_video_master #(.SIM_PPM(SIM_PPM)) master(.ref_clk(ref_clk),.service_clk(service_clk),.reset_n(reset_n),
  .clock_select(clock_select),.divided(divided),.pixel_clk(pixel_clk),.output_reset_n(pixel_reset_n),
  .dot_event(master_dot),.ready(master_ready),.clock_25(clock_25),.active_divided(active_divided),.fault(master_fault),.clock_debug(clock_debug));
 // The epoch clears the FIFO of both clocks asynchronously. raster_ready is
 // deep logic that takes the raster counters of the video chip, so it can
 // pulse between two clock edges while its settled value stays high. The
 // clear is therefore a register: only a settled value reaches it.
 (* preserve,dont_merge *) reg epoch_n=0;
 always @(posedge service_clk or negedge reset_n)
  if(!reset_n)epoch_n<=0;else epoch_n<=master_ready&&raster_ready;
 assign source_epoch_n=epoch_n;
 assign output_epoch_n=source_epoch_n;
 pcs286_mister_video_retime #(.DYNAMIC_DIVIDER(1)) transport(.reset_n(source_epoch_n),
  .source_clk(service_clk),.source_ce(source_ce),.source_hs(source_hs),.source_vs(source_vs),.source_de(source_de),.source_rgb(source_rgb),
  .source_ready(write_ready),.source_fault(write_fault),.destination_clk(pixel_clk),.destination_divided(active_divided),
  .destination_active(output_ready),.destination_ce(pixel_ce),.destination_hs(hs),.destination_vs(vs),.destination_de(de),
  .destination_rgb(rgb),.destination_fault(read_fault));
 assign output_fault=read_fault;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] fault_sync=0;
 always @(posedge service_clk or negedge reset_n)
  if(!reset_n)begin fault_sync<=0;service_fault<=0;end
  else begin
   fault_sync<={fault_sync[0],read_fault};
   if(master_fault)service_fault<=1;
   else if(!master_ready)service_fault<=0;
   else if(write_fault||fault_sync[1]||master_fault)service_fault<=1;
  end
endmodule
