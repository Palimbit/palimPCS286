// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Intel PLL-reconfiguration host only.
// Register contract: Altera PLL Reconfig Avalon-MM, Cyclone V (MiSTer pll_cfg).
module pcs286_mister_pll_control #(parameter integer TIMEOUT_CYCLES=250000,RECOVERY_CYCLES=64)(
 input wire clk,reset_n,select_28,pll_locked,waitrequest,
 output wire write,output reg [5:0] address,output reg [31:0] writedata,
 output reg ready=0,output reg recovery_reset=0,fault=0,output reg active_28=0,
 output wire released
);
 // reset_n is asynchronous to clk. It asserts at once and is released on clk
 // through two registers; every register below uses the released copy, so
 // all of them leave reset on the same clock edge.
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] release_sync=0;
 always @(posedge clk or negedge reset_n)
  if(!reset_n)release_sync<=0;else release_sync<={release_sync[0],1'b1};
 assign released=release_sync[1];
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] request_sync=3;
 always @(posedge clk or negedge released)
  if(!released)request_sync<=3;else request_sync<={request_sync[0],select_28};
 // The PLL lock output is asynchronous to clk: two registers before any use.
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] lock_sync=0;
 always @(posedge clk or negedge released)
  if(!released)lock_sync<=0;else lock_sync<={lock_sync[0],pll_locked};
 wire locked=lock_sync[1];
 localparam BOOT=0,IDLE=1,WRITE=2,WAIT_BUSY=3,WAIT_DONE=4,SETTLE=5,RECOVER=6;
 localparam MAX_CYCLES=TIMEOUT_CYCLES>RECOVERY_CYCLES?TIMEOUT_CYCLES:RECOVERY_CYCLES;
 // An illegal state code returns to the reset state.
 (* syn_encoding="safe" *) reg [2:0] state=BOOT;reg [2:0] step=0;reg target_28=0,programmed=0;
 reg [5:0] settle=0;reg [$clog2(MAX_CYCLES+1)-1:0] watchdog=0;
 // ready is a register: it crosses to the service clock.
 wire qualified=state==IDLE&&programmed&&locked&&active_28==request_sync[1]&&!fault;
 always @(posedge clk or negedge released)
  if(!released)ready<=0;else ready<=qualified;
 assign write=state==WRITE;
 // Reset the peripheral as well as abandoning an incomplete Avalon tuple.
 // Only the pixel PLL/management block is reset; CPU/service clocks continue.
 always_comb begin
  address=0;writedata=0;
  case(step)
   0:begin address=0;writedata=0;end // waitrequest mode
   // Integer loop fixed by the PLL parameters (N=8, M=145, 906.25 MHz VCO).
   // Only output counter 0 changes: 16+16=32 -> 28.320312 MHz,
   // 18+18=36 -> 25.173611 MHz.
   1:begin address=5;writedata=target_28?32'h00001010:32'h00001212;end
   2:begin address=2;writedata=0;end // apply and wait for lock
   default:begin end
  endcase
 end
 always @(posedge clk or negedge released)begin
  if(!released)begin state<=BOOT;step<=0;target_28<=0;active_28<=0;programmed<=0;settle<=0;watchdog<=0;fault<=0;recovery_reset<=0;end
  else if(state==RECOVER)begin
   step<=0;programmed<=0;settle<=0;
   if(watchdog==RECOVERY_CYCLES-1)begin watchdog<=0;state<=BOOT;recovery_reset<=0;end
   else watchdog<=watchdog+1'b1;
  end else if(state!=IDLE&&state!=BOOT&&watchdog==TIMEOUT_CYCLES-1)begin
   fault<=1;state<=RECOVER;recovery_reset<=1;watchdog<=0;programmed<=0;settle<=0;
  end else begin
   if(state==IDLE||state==BOOT)watchdog<=0;else watchdog<=watchdog+1'b1;
   case(state)
    BOOT:if(settle==7)begin state<=IDLE;settle<=0;end else settle<=settle+1'b1;
    IDLE:if(!programmed||request_sync[1]!=active_28)begin target_28<=request_sync[1];step<=0;state<=WRITE;end
     else if(!locked)begin settle<=0;state<=WAIT_DONE;end
    WRITE:if(!waitrequest)begin if(step==2)state<=WAIT_BUSY;else step<=step+1'b1;end
    WAIT_BUSY:if(waitrequest)state<=WAIT_DONE;
    WAIT_DONE:if(!waitrequest&&locked)begin settle<=0;state<=SETTLE;end
    SETTLE:if(!locked)begin settle<=0;state<=WAIT_DONE;end
     else if(settle==31)begin active_28<=target_28;programmed<=1;fault<=0;state<=IDLE;end
     else settle<=settle+1'b1;
    default:begin fault<=1;state<=RECOVER;recovery_reset<=1;watchdog<=0;programmed<=0;settle<=0;end
   endcase
  end
 end
endmodule
