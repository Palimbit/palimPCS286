// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Count actual output dot-clock edges; do not synthesize another nominal rate.
module pcs286_mister_video_master #(parameter real SIM_PPM=0.0)(
 input wire ref_clk,service_clk,reset_n,input wire [1:0] clock_select,input wire divided,
 output wire pixel_clk,output_reset_n,dot_event,ready,clock_25,active_divided,
 output wire fault,output wire [7:0] clock_debug
);
 reg [1:0] mode=2'b10;reg run=0;reg [5:0] settle=0;
 wire pll_locked,config_fault;wire supported=!clock_select[1];wire [1:0] requested={clock_select[0],divided};
 pcs286_mister_pixel_pll #(.SIM_PPM(SIM_PPM)) clocks(.ref_clk(ref_clk),.service_clk(service_clk),
  .reset_n(reset_n),.select_28(mode[1]),.pixel_clk(pixel_clk),.locked(pll_locked),.config_fault(config_fault),.clock_debug(clock_debug));
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] lock_sync=0;
 always @(posedge service_clk or negedge reset_n)
  if(!reset_n)lock_sync<=0;else lock_sync<={lock_sync[0],pll_locked};
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] clock_fault_sync=0;
 always @(posedge service_clk or negedge reset_n)
  if(!reset_n)clock_fault_sync<=0;else clock_fault_sync<={clock_fault_sync[0],config_fault};
 wire [1:0] target=!supported?2'b10:requested;
 // Assert the epoch reset before switching. Require a settled selection and
 // locked clock before releasing either side. Guest register contents survive.
 always @(posedge service_clk or negedge reset_n)begin
  if(!reset_n)begin mode<=2'b10;run<=0;settle<=0;end
  else if(run)begin
   if(target!=mode||!lock_sync[1])begin run<=0;settle<=0;end
  end else if(target!=mode)begin mode<=target;settle<=0;end
  else if(!lock_sync[1])settle<=0;
  else if(settle==31)run<=1;
  else settle<=settle+1'b1;
 end
 // run follows the synchronised lock (lock_sync); the raw lock of the
 // reference-clock controller does not enter this domain.
 wire epoch=reset_n&&run;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] release_pixel=0;
 always @(posedge pixel_clk or negedge epoch)
  if(!epoch)release_pixel<=0;else release_pixel<={release_pixel[0],1'b1};
 assign output_reset_n=release_pixel[1];
 assign ready=epoch&&supported&&mode==requested;
 assign clock_25=!mode[1];assign active_divided=mode[0];
 reg [5:0] produced=0,consumed=0;
 reg backlog_fault=0;
 assign fault=backlog_fault||clock_fault_sync[1];
 (* preserve,dont_merge *) reg [5:0] gray=0;
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [5:0] gray_sync1=0,gray_sync2=0;
 function automatic [5:0] decode(input [5:0] value);
  integer i;begin decode[5]=value[5];for(i=4;i>=0;i=i-1)decode[i]=decode[i+1]^value[i];end
 endfunction
 // The output counter must also leave reset on its own clock. The epoch
 // originates in service_clk and must not directly release its Gray bits.
 always @(posedge pixel_clk or negedge output_reset_n)
  if(!output_reset_n)begin produced<=0;gray<=0;end
  else begin produced<=produced+1'b1;gray<=((produced+1'b1)>>1)^(produced+1'b1);end
 wire [5:0] pending_dots=decode(gray_sync2)-consumed;
 assign dot_event=ready&&pending_dots!=0&&!fault;
 always @(posedge service_clk or negedge epoch)begin
  if(!epoch)begin gray_sync1<=0;gray_sync2<=0;consumed<=0;backlog_fault<=0;end
  else begin
   gray_sync1<=gray;gray_sync2<=gray_sync1;
   if(pending_dots[5])backlog_fault<=1;
   if(pending_dots!=0&&!fault)consumed<=consumed+1'b1;
  end
 end
endmodule
