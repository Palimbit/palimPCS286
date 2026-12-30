// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// HPS mount metadata outlives BIOS reset. Serialize every selected slot.
// Only the host changes a mount: the write protection of the menu is looked at
// when each write starts (pcs286_mister_media) and never mounts again.
module pcs286_mister_mounts(
 input wire clk,reset_n,img_readonly,input wire [2:0] img_mounted,input wire [63:0] img_size,
 output wire settled,output reg [2:0] invalid_size=0,
 output reg mount_valid=0,output reg [1:0] mount_unit=0,
 output reg mount_present=0,mount_writable=0,output reg [31:0] mount_sectors=0,mount_epoch=0
);
 reg [2:0] seen=0,dirty=0,present=0,host_readonly=7;
 reg [31:0] sectors[0:2],epoch[0:2];
 wire [2:0] arrivals=img_mounted & ~seen;
 wire [1:0] chosen=dirty[0]?2'd0:dirty[1]?2'd1:2'd2;
 assign settled=!(|dirty) && !(|img_mounted) && !mount_valid;
 integer i;
 always @(posedge clk)begin
  mount_valid<=0;
  if(!reset_n)begin
   seen<=0;dirty<=0;present<=0;invalid_size<=0;host_readonly<=7;mount_writable<=0;
   mount_unit<=0;mount_present<=0;mount_sectors<=0;mount_epoch<=0;
   for(i=0;i<3;i=i+1)begin sectors[i]<=0;epoch[i]<=0;end
  end else begin
   seen<=img_mounted;
   if(|dirty)begin
    mount_valid<=1;mount_unit<=chosen;mount_present<=present[chosen];
    mount_writable<=present[chosen] && !host_readonly[chosen];
    mount_sectors<=sectors[chosen];mount_epoch<=epoch[chosen];dirty[chosen]<=0;
   end
   for(i=0;i<3;i=i+1)begin
    if(arrivals[i])begin epoch[i]<=epoch[i]+1'b1;dirty[i]<=1;end
    if(arrivals[i])begin
    host_readonly[i]<=img_readonly;
    // PCS286 floppy, two-sector CMOS journal and translated ATA20/40MB.
    if(img_size==0 || (i==0 && (img_size==737280 || img_size==1474560)) || (i==1 && img_size==1024) || (i==2 && (img_size==21411840 || img_size==42864640)))begin
     present[i]<=img_size!=0;sectors[i]<=img_size[40:9];invalid_size[i]<=0;
    end else begin present[i]<=0;sectors[i]<=0;invalid_size[i]<=i!=1;end
    end
   end
  end
 end
endmodule
