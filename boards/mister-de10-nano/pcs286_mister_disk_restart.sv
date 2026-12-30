// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The BIOS looks for the fixed disk only at POST, and DOS keeps in memory what
// it read of the image. A fixed disk image mounted, changed or taken out from
// the menu restarts the machine, by the same way as its Reset. An image of a
// size the machine does not take is no disk. The empty slot emptied again
// restarts nothing. The images saved in the settings are mounted while the host
// still holds the machine in reset: they add no second start.
`timescale 1ns/1ps
module pcs286_mister_disk_restart(
 // clk is that of the host port. mounted: the notice of the slot of the fixed
 // disk, with image_size valid when it rises.
 input wire clk,mounted,input wire [63:0] image_size,
 output reg restart=0
);
 localparam [63:0] SIZE_20=64'd21411840,SIZE_40=64'd42864640;
 wire usable=image_size==SIZE_20||image_size==SIZE_40;
 reg mounted_q=0,present=0;reg [11:0] left=0;
 always @(posedge clk)begin
  mounted_q<=mounted;
  if(left!=0)left<=left-1'b1;else restart<=0;
  if(mounted&&!mounted_q)begin
   present<=usable;
   if(usable||present)begin restart<=1;left<=12'hfff;end
  end
 end
endmodule
