// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// How this FPGA applies the HT101A RESETCPU to the Palim286 CPU. The chip
// (palim_ht101a, palimHeadland) decodes the reset requests: RC and the
// shutdown cycle, one clock each (reset_request), and keeps RESETCPU active
// while RC is asserted (reset_hold). The data sheet gives no RESETCPU length:
// RESET_CYCLES is this board's choice.
//
// The CPU is reset only at an instruction boundary (retired, halted or shut
// down) once the bus is drained (drain_ready), so that no memory or I/O
// transfer is cut; a request is kept until then. A CPU or host failure
// (cpu_fault) stops the CPU for diagnosis and is not cleared by a reset
// request. board_reset is the system reset.
module pcs286_cpu_control #(parameter RESET_CYCLES=4)(
 input wire clk,board_reset,reset_request,reset_hold,cpu_retired,cpu_halted,cpu_fault,cpu_shutdown,drain_ready,
 output wire cpu_run,cpu_reset,output reg reset_pending=0,output reg [31:0] reset_count=0,
 output reg host_failure=0
);
 localparam RUN=0,DRAIN=1,RESETTING=2;
 reg [1:0] state=RUN;reg [$clog2(RESET_CYCLES+1)-1:0] remaining=0;
 wire boundary=cpu_retired||cpu_halted||cpu_shutdown;
 // retired is a registered event: the CPU is at its boundary in this cycle.
 // The next dispatch is held at once, before the state enters DRAIN.
 assign cpu_run=!board_reset&&!host_failure&&!cpu_fault&&state==RUN&&!((reset_pending||reset_request)&&boundary);
 assign cpu_reset=board_reset||state==RESETTING;
 initial if(RESET_CYCLES<1)$fatal(1,"reset duration must be positive");
 always @(posedge clk)begin
  if(board_reset)begin
   state<=RUN;reset_pending<=0;remaining<=0;reset_count<=0;host_failure<=0;
  end else begin
   if(reset_request)reset_pending<=1;
   if(cpu_fault)host_failure<=1;
   if(!host_failure&&!cpu_fault)case(state)
    RUN:if((reset_pending||reset_request)&&boundary)state<=DRAIN;
    DRAIN:if(drain_ready)begin state<=RESETTING;remaining<=($clog2(RESET_CYCLES+1))'(RESET_CYCLES);reset_pending<=0;reset_count<=reset_count+1;end
    // RESETCPU holds while RC is asserted.
    RESETTING:if(remaining>1)remaining<=remaining-1;
      else if(!reset_hold)begin state<=RUN;remaining<=0;end
   endcase
  end
 end
endmodule
