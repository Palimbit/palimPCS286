// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Passive first-failure mailbox.
`timescale 1ns/1ps
module pcs286_mister_io_fault(
 input wire cpu_clk,video_clk,cpu_reset,video_reset,cpu_failed,protected_mode,
 input wire [319:0] cpu_state,
 input wire [127:0] bus_state,
 input wire [7:0] fault_opcode,
 output wire [95:0] fault_info
);
 reg valid=0;
 (* preserve *) reg [95:0] fault_hold=0;
 wire io_error=bus_state[67]&&bus_state[66]&&(|bus_state[65:64]);
 // Existing debug exports only. Hold payload until menu reset; CPU-only
 // reset cannot erase the access that caused the failure.
 always @(posedge cpu_clk)begin
  if(cpu_reset)begin valid<=0;fault_hold<=0;end
  else if(!valid&&(io_error||cpu_failed))begin
   valid<=1;
   fault_hold<={cpu_state[62:40],io_error,bus_state[9:8],protected_mode,
    io_error?bus_state[65:64]:2'b0,io_error&&bus_state[68],io_error&&bus_state[69],1'b1,
    cpu_state[159:144],cpu_state[103:88],
    io_error?bus_state[111:96]:{1'b0,cpu_state[6:0],fault_opcode},
    io_error?bus_state[127:112]:16'b0};
  end
 end
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] valid_sync=0;
 reg captured=0;
 (* preserve *) reg [95:0] fault_payload=0;
 always @(posedge video_clk)begin
  if(video_reset)begin valid_sync<=0;captured<=0;fault_payload<=0;end
  else begin
   valid_sync<={valid_sync[0],valid};
   if(valid_sync[1]&&!captured)begin fault_payload<=fault_hold;captured<=1;end
  end
 end
 assign fault_info=captured?fault_payload:96'b0;
endmodule
