// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Presentation-only transport. Clock selection/cadence belong to video_master.
// Transfer complete pixel samples to a regular dot-clock domain. Neither
// the memory/CPU clocks nor the guest CRTC/status timers are changed here.
module pcs286_mister_video_retime #(
 parameter integer ADDRESS_BITS=5, PIXEL_DIVIDER=2, DYNAMIC_DIVIDER=0,
 parameter integer PREFILL=1<<(ADDRESS_BITS-1)
)(
 input wire reset_n,source_clk,source_ce,
 input wire source_hs,source_vs,source_de,input wire [15:0] source_rgb,
 output wire source_ready,output reg source_fault=0,
 input wire destination_clk,input wire destination_divided,
 output wire destination_active,
 output reg destination_ce=0,destination_hs=1,destination_vs=0,destination_de=0,
 output reg [15:0] destination_rgb=0,output reg destination_fault=0
);
 localparam integer POINTER_BITS=ADDRESS_BITS+1;
 localparam integer PHASE_BITS=PIXEL_DIVIDER>1?$clog2(PIXEL_DIVIDER):1;
 reg [18:0] pixels[0:(1<<ADDRESS_BITS)-1];
 reg [POINTER_BITS-1:0] write_binary=0,read_binary=0;
 (* preserve,dont_merge *) reg [POINTER_BITS-1:0] write_gray=0,read_gray=0;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [POINTER_BITS-1:0] read_sync1=0,read_sync2=0,write_sync1=0,write_sync2=0;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] source_release=0,destination_release=0;
 always @(posedge source_clk or negedge reset_n)
  if(!reset_n)source_release<=0;else source_release<={source_release[0],1'b1};
 always @(posedge destination_clk or negedge reset_n)
  if(!reset_n)destination_release<=0;else destination_release<={destination_release[0],1'b1};
 function automatic [POINTER_BITS-1:0] binary(input [POINTER_BITS-1:0] gray);
  integer i;begin binary[POINTER_BITS-1]=gray[POINTER_BITS-1];
   for(i=POINTER_BITS-2;i>=0;i=i-1)binary[i]=binary[i+1]^gray[i];
  end
 endfunction
 wire full=write_gray=={~read_sync2[POINTER_BITS-1:POINTER_BITS-2],read_sync2[POINTER_BITS-3:0]};
 wire empty=read_gray==write_sync2;
 wire [POINTER_BITS-1:0] occupancy=binary(write_sync2)-read_binary;
 assign source_ready=source_release[1]&&!full;
 always @(posedge source_clk or negedge source_release[1])begin
  if(!source_release[1])begin write_binary<=0;write_gray<=0;read_sync1<=0;read_sync2<=0;source_fault<=0;end
  else begin
   read_sync1<=read_gray;read_sync2<=read_sync1;
   if(source_ce)begin
    if(full)source_fault<=1;
    else begin
     pixels[write_binary[ADDRESS_BITS-1:0]]<={source_hs,source_vs,source_de,source_rgb};
     write_binary<=write_binary+1'b1;
     write_gray<=((write_binary+1'b1)>>1)^(write_binary+1'b1);
    end
   end
  end
 end
 reg started=0;reg [PHASE_BITS-1:0] phase=0;
 assign destination_active=destination_release[1]&&started&&!destination_fault;
 wire [31:0] divider=DYNAMIC_DIVIDER?(destination_divided?32'd2:32'd1):PIXEL_DIVIDER;
 always @(posedge destination_clk or negedge destination_release[1])begin
  if(!destination_release[1])begin
   read_binary<=0;read_gray<=0;write_sync1<=0;write_sync2<=0;started<=0;phase<=0;
   destination_ce<=0;destination_hs<=1;destination_vs<=0;destination_de<=0;destination_rgb<=0;destination_fault<=0;
  end else begin
   write_sync1<=write_gray;write_sync2<=write_sync1;destination_ce<=0;
   if(!started)begin
    phase<=0;if(occupancy>=PREFILL)started<=1;
   end else if(phase==divider-1)begin
    phase<=0;
    if(empty)begin destination_fault<=1;destination_de<=0;destination_rgb<=0;end
    else begin
     {destination_hs,destination_vs,destination_de,destination_rgb}<=pixels[read_binary[ADDRESS_BITS-1:0]];
     destination_ce<=1;read_binary<=read_binary+1'b1;
     read_gray<=((read_binary+1'b1)>>1)^(read_binary+1'b1);
    end
   end else phase<=phase+1'b1;
  end
 end
`ifndef SYNTHESIS
 initial if(ADDRESS_BITS<2||PIXEL_DIVIDER<1||PREFILL<4||PREFILL>=(1<<ADDRESS_BITS))
  $fatal(1,"Invalid video presentation FIFO parameters");
`endif
endmodule
