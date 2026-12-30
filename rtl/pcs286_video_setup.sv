// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// PVGA1A setup ports in AT bus mode (PVGA1A data sheet p.19-96):
// - 46E8h, internal and write-only: bit 4 set puts the chip in setup mode,
//   in which port 102h can be accessed. BIOS 1.42 writes 16h, then 01h to
//   102h, then 0Eh (F000:05F0-0607), and 06h/0Eh to turn video off and on
//   (F000:571B, F000:B10E-B1E6). It never reads 46E8h.
// - 102h, Option Select Byte 1, internal: read and written only in setup
//   mode. Bit 0 set: the chip is functional; clear: it answers only setup
//   reads and writes.
// 102h bit 0 is the sleep state: clear, the chip disregards I/O and memory
// operations other than setup; select_latch[0] gates the board's video path
// (pcs286_video_bus). The data sheet gives no AT-mode reset value (it has
// the POST wake the chip after power on in MCA mode). BIOS 1.42 reads and
// writes the video ports and the video RAM before it first writes 01h to
// 102h, so on this board the chip is awake after reset: reset sets 102h to
// 01h (other bits 0, unknown). Outside setup mode 102h is not
// decoded (error 1), as is a read of 46E8h. Words and debug writes are
// refused (error 2).
// 46E8h is "partially decoded" (p.19-96) without saying which address bits;
// the board decode compares all 16 bits (unknown, minimal reading).
`timescale 1ns/1ps
module pcs286_video_setup(input wire clk,reset,access,writing,word_access,debug_access,
 input wire [15:0] port,input wire [7:0] wdata,
 output reg [7:0] rdata,output reg [1:0] error,
 output reg [7:0] setup_latch=0,select_latch=8'h01);
 wire setup_port=port==16'h46e8,option_port=port==16'h0102;
 wire setup_mode=setup_latch[4];
 always @* begin
  rdata=0;error=0;
  if(access)begin
   if(word_access||(writing&&debug_access))error=2;
   else if(setup_port)begin if(!writing)error=1;end
   else if(option_port&&setup_mode)begin if(!writing)rdata=select_latch;end
   else error=1;
  end
 end
 always @(posedge clk)
  if(reset)begin setup_latch<=0;select_latch<=8'h01;end
  else if(access&&writing&&error==0)begin
   if(setup_port)setup_latch<=wdata;else select_latch<=wdata;
  end
endmodule
