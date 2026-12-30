// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Adapt one shared FDC sector port to A/B mailboxes in the client clock.
// Retain ownership through ACK and mailbox response release. Mounts are queued.
module pcs86_floppy_pair_media_port #(parameter PROFILE_ENABLE=0)(
 input wire clk,reset_n,
 input wire profile_valid,input wire [1:0] profile_enabled,profile_high_density,
 input wire f_req_valid,f_req_write,f_req_unit,input wire [31:0] f_req_lba,f_req_epoch,
 output wire f_req_ready,input wire f_write_valid,input wire [8:0] f_write_index,
 input wire [7:0] f_write_data,output wire f_write_ready,
 output wire f_rsp_valid,output wire [3:0] f_rsp_error,input wire f_rsp_ready,
 input wire [8:0] f_read_addr,output wire [7:0] f_read_data,
 output wire [1:0] c_req_valid,c_req_write,output wire [63:0] c_req_lba,c_req_epoch,
 input wire [1:0] c_req_ready,output wire [1:0] c_write_valid,
 output wire [17:0] c_write_index,output wire [15:0] c_write_data,input wire [1:0] c_write_ready,
 input wire [1:0] c_rsp_valid,input wire [7:0] c_rsp_error,output wire [1:0] c_rsp_ready,
 output wire [17:0] c_read_addr,input wire [15:0] c_read_data,
 input wire [1:0] c_mount_valid,c_mount_present,c_mount_writable,
 input wire [63:0] c_mount_sectors,c_mount_epoch,
 output wire f_mount_valid,f_mount_drive,f_mount_present,f_mount_writable,
 output wire [31:0] f_mount_sectors,f_mount_epoch,
 output wire f_config_valid,output wire [1:0] f_drive_enabled,f_drive_high_density,
 output reg fault=0
);
 reg busy=0,releasing=0,owner=0,profile_started=0;
 reg [1:0] enabled=3,high_density=3;
 wire changing=PROFILE_ENABLE!=0 && profile_valid;
 wire overflow;
 wire accepting=f_req_valid && f_req_ready;
 assign f_req_ready=reset_n && !fault && !overflow && !changing && !busy && c_req_ready[f_req_unit];
 assign c_req_valid=reset_n && !fault && !overflow && !changing && !busy && f_req_valid?(2'b01<<f_req_unit):2'b00;
 assign c_req_write={2{f_req_write}};
 assign c_req_lba={f_req_lba,f_req_lba};assign c_req_epoch={f_req_epoch,f_req_epoch};
 assign c_write_valid=reset_n && busy && !releasing && f_write_valid?(2'b01<<owner):2'b00;
 assign c_write_index={f_write_index,f_write_index};assign c_write_data={f_write_data,f_write_data};
 assign f_write_ready=reset_n && busy && !releasing && c_write_ready[owner];
 assign f_rsp_valid=reset_n && busy && !releasing && c_rsp_valid[owner];
 assign f_rsp_error=c_rsp_error[4*owner+:4];
 assign c_rsp_ready=reset_n && busy && !releasing && f_rsp_ready?(2'b01<<owner):2'b00;
 assign c_read_addr={f_read_addr,f_read_addr};assign f_read_data=c_read_data[8*owner+:8];
 // Four entries can accept two simultaneous mounts without dropping either.
 reg [66:0] mounts[0:3];reg [1:0] head=0,tail=0;reg [2:0] count=0;
 wire pop=reset_n && !fault && count!=0;
 wire [2:0] arrivals={2'd0,c_mount_valid[0]}+{2'd0,c_mount_valid[1]};
 wire [3:0] next_count={1'b0,count}+{1'b0,arrivals}-(pop?4'd1:4'd0);
 assign overflow=reset_n && !fault && next_count>4;
 wire [1:0] second_tail=tail+{1'b0,c_mount_valid[0]};
 wire [66:0] current=mounts[head];
 assign f_mount_valid=pop && !overflow;
 assign f_mount_drive=current[66];assign f_mount_present=current[65];
 assign f_mount_writable=current[64];assign f_mount_sectors=current[63:32];
 assign f_mount_epoch=current[31:0];
 // Capability preset for this integration demo: both drives accept DD/HD.
 // This does not claim or change original BIOS jumpers. Profile UI is separate.
 assign f_config_valid=reset_n && (!profile_started || overflow || changing);
 assign f_drive_enabled=(fault || overflow)?2'b00:changing?profile_enabled:enabled;
 assign f_drive_high_density=changing?profile_high_density:high_density;
 always @(posedge clk)begin
  if(!reset_n)begin busy<=0;releasing<=0;owner<=0;profile_started<=0;fault<=0;head<=0;tail<=0;count<=0;enabled<=3;high_density<=3;end
  else begin
   profile_started<=1;
   if(changing)begin enabled<=profile_enabled;high_density<=profile_high_density;end
   if(accepting)begin busy<=1;owner<=f_req_unit;releasing<=0;end
   if(f_rsp_valid && f_rsp_ready)releasing<=1;
   if(busy && releasing && !c_rsp_valid[owner])begin busy<=0;releasing<=0;end
   if(overflow)begin fault<=1;count<=0;end
   else if(!fault)begin
    count<=next_count[2:0];
    if(pop)head<=head+2'd1;
    if(c_mount_valid[0])mounts[tail]<={1'b0,c_mount_present[0],c_mount_writable[0],c_mount_sectors[31:0],c_mount_epoch[31:0]};
    if(c_mount_valid[1])mounts[second_tail]<={1'b1,c_mount_present[1],c_mount_writable[1],c_mount_sectors[63:32],c_mount_epoch[63:32]};
    tail<=tail+arrivals[1:0];
   end
  end
 end
endmodule
