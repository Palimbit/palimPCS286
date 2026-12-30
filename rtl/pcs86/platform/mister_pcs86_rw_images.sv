// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// MiSTer-only write/readback service. Existing native mailboxes drain client reset.
module pcs286_mister_images #(parameter TIMEOUT_CYCLES=28125000)(
 input wire clk,client_clk,reset_n,client_up,img_readonly,
 input wire [2:0] img_mounted,input wire [63:0] img_size,
 output wire [2:0] sd_rd,sd_wr,output wire [7:0] sd_buff_din,output wire [31:0] sd_lba,
 input wire [2:0] sd_ack,input wire sd_buff_wr,
 input wire [13:0] sd_buff_addr,input wire [7:0] sd_buff_dout,
 output wire fault,
 input wire f_req_valid,f_req_write,f_req_unit,input wire [31:0] f_req_lba,f_req_epoch,
 output wire f_req_ready,input wire f_write_valid,input wire [8:0] f_write_index,
 input wire [7:0] f_write_data,output wire f_write_ready,
 output wire f_rsp_valid,output wire [3:0] f_rsp_error,input wire f_rsp_ready,
 input wire [8:0] f_read_addr,output wire [7:0] f_read_data,
 output wire f_mount_valid,f_mount_drive,f_mount_present,f_mount_writable,
 output wire [31:0] f_mount_sectors,f_mount_epoch,
 output wire f_config_valid,output wire [1:0] f_drive_enabled,f_drive_high_density,
 input wire x_req_valid,x_req_write,input wire [31:0] x_req_lba,x_req_epoch,
 output wire x_req_ready,input wire x_write_valid,input wire [8:0] x_write_index,
 input wire [7:0] x_write_data,output wire x_write_ready,
 output wire x_rsp_valid,output wire [3:0] x_rsp_error,input wire x_rsp_ready,
 input wire [8:0] x_read_addr,output wire [7:0] x_read_data,
 output wire x_mount_valid,x_mount_present,x_mount_writable,
 output wire [31:0] x_mount_sectors,x_mount_epoch
);
 wire mount_valid,mount_present,mount_writable,settled,quarantined,worker_idle,pair_fault,bridge_quarantined;
 wire [2:0] invalid_size;wire [1:0] mount_unit;
 wire [31:0] mount_sectors,mount_epoch;
 pcs286_mister_mounts catalog(.clk(clk),.reset_n(reset_n),.img_readonly(img_readonly),
  .img_mounted(img_mounted),.img_size(img_size),.settled(settled),.invalid_size(invalid_size),
  .mount_valid(mount_valid),.mount_unit(mount_unit),.mount_present(mount_present),.mount_writable(mount_writable),
  .mount_sectors(mount_sectors),.mount_epoch(mount_epoch));
 assign fault=pair_fault || quarantined || bridge_quarantined || (|invalid_size);
 reg profile_set=0;
 always @(posedge client_clk)if(!client_up)profile_set<=0;else profile_set<=1;
 wire [2:0] c_req_valid,c_req_write,c_req_ready,c_write_valid,c_write_ready,c_rsp_valid,c_rsp_ready;
 wire [95:0] c_req_lba,c_req_epoch,c_mount_sectors,c_mount_epoch;
 wire [26:0] c_write_index,c_read_addr;wire [23:0] c_write_data,c_read_data;
 wire [11:0] c_rsp_error;wire [2:0] c_mount_valid,c_mount_present,c_mount_writable;
 assign c_req_valid[2]=x_req_valid;assign c_req_write[2]=x_req_write;
 assign c_req_lba[95:64]=x_req_lba;assign c_req_epoch[95:64]=x_req_epoch;
 assign x_req_ready=c_req_ready[2];assign c_write_valid[2]=x_write_valid;
 assign c_write_index[26:18]=x_write_index;assign c_write_data[23:16]=x_write_data;
 assign x_write_ready=c_write_ready[2];assign x_rsp_valid=c_rsp_valid[2];
 assign x_rsp_error=c_rsp_error[11:8];assign c_rsp_ready[2]=x_rsp_ready;
 assign c_read_addr[26:18]=x_read_addr;assign x_read_data=c_read_data[23:16];
 assign x_mount_valid=c_mount_valid[2];assign x_mount_present=c_mount_present[2];
 assign x_mount_writable=c_mount_writable[2];assign x_mount_sectors=c_mount_sectors[95:64];
 assign x_mount_epoch=c_mount_epoch[95:64];
 pcs86_floppy_pair_media_port #(.PROFILE_ENABLE(1)) pair(.clk(client_clk),.reset_n(client_up),
  .profile_valid(client_up && !profile_set),.profile_enabled(2'b11),.profile_high_density(2'b00),
  .f_req_valid(f_req_valid),.f_req_write(f_req_write),.f_req_unit(f_req_unit),
  .f_req_lba(f_req_lba),.f_req_epoch(f_req_epoch),.f_req_ready(f_req_ready),
  .f_write_valid(f_write_valid),.f_write_index(f_write_index),.f_write_data(f_write_data),.f_write_ready(f_write_ready),
  .f_rsp_valid(f_rsp_valid),.f_rsp_error(f_rsp_error),.f_rsp_ready(f_rsp_ready),
  .f_read_addr(f_read_addr),.f_read_data(f_read_data),
  .c_req_valid(c_req_valid[1:0]),.c_req_write(c_req_write[1:0]),.c_req_lba(c_req_lba[63:0]),.c_req_epoch(c_req_epoch[63:0]),
  .c_req_ready(c_req_ready[1:0]),.c_write_valid(c_write_valid[1:0]),.c_write_index(c_write_index[17:0]),
  .c_write_data(c_write_data[15:0]),.c_write_ready(c_write_ready[1:0]),
  .c_rsp_valid(c_rsp_valid[1:0]),.c_rsp_error(c_rsp_error[7:0]),.c_rsp_ready(c_rsp_ready[1:0]),
  .c_read_addr(c_read_addr[17:0]),.c_read_data(c_read_data[15:0]),
  .c_mount_valid(c_mount_valid[1:0]),.c_mount_present(c_mount_present[1:0]),.c_mount_writable(c_mount_writable[1:0]),
  .c_mount_sectors(c_mount_sectors[63:0]),.c_mount_epoch(c_mount_epoch[63:0]),
  .f_mount_valid(f_mount_valid),.f_mount_drive(f_mount_drive),.f_mount_present(f_mount_present),.f_mount_writable(f_mount_writable),
  .f_mount_sectors(f_mount_sectors),.f_mount_epoch(f_mount_epoch),
  .f_config_valid(f_config_valid),.f_drive_enabled(f_drive_enabled),.f_drive_high_density(f_drive_high_density),.fault(pair_fault));
 wire req_valid,req_write,req_ready,rsp_valid,rsp_ready;wire [1:0] req_unit;
 wire [31:0] req_lba,req_epoch;wire [3:0] bridge_error;
 wire [8:0] read_addr,write_addr;wire [7:0] read_data,write_data;
 wire [7:0] worker_error;
 pcs86_media_sector_rw_fabric3 #(.UPLOAD_TIMEOUT_CYCLES(TIMEOUT_CYCLES)) fabric(
  .reset_n(reset_n),.client_clk(client_clk),.service_clk(clk),.client_reset_n({3{client_up}}),
  .s_req_valid(c_req_valid),.s_req_write(c_req_write),.s_req_lba(c_req_lba),.s_req_epoch(c_req_epoch),.s_req_ready(c_req_ready),
  .s_write_valid(c_write_valid),.s_write_index(c_write_index),.s_write_data(c_write_data),.s_write_ready(c_write_ready),
  .s_rsp_valid(c_rsp_valid),.s_rsp_error(c_rsp_error),.s_rsp_ready(c_rsp_ready),.s_read_addr(c_read_addr),.s_read_data(c_read_data),
  .s_mount_valid(c_mount_valid),.s_mount_present(c_mount_present),.s_mount_writable(c_mount_writable),
  .s_mount_sectors(c_mount_sectors),.s_mount_epoch(c_mount_epoch),
  .m_req_valid(req_valid),.m_req_write(req_write),.m_req_unit(req_unit),.m_req_lba(req_lba),.m_req_epoch(req_epoch),
  .m_req_ready(req_ready),.m_rsp_valid(rsp_valid),.m_rsp_error(bridge_error==3?worker_error[3:0]:bridge_error),.m_rsp_ready(rsp_ready),
  .m_read_addr(read_addr),.m_read_data(read_data),.m_write_addr(write_addr),.m_write_data(write_data),
  .mount_valid(mount_valid),.mount_unit(mount_unit),.mount_present(mount_present),.mount_writable(mount_writable),
  .mount_sectors(mount_sectors),.mount_epoch(mount_epoch));
 wire bridge_ready,pending,writing,reply_valid,data_valid,packet_end;
 wire [1:0] worker_unit;wire [31:0] worker_lba,worker_epoch,token,reply_token;
 wire [7:0] data_byte;
 wire [8:0] worker_read_addr;wire [7:0] worker_read_data;
 wire admit=worker_idle && settled && !bridge_quarantined;
 assign req_ready=bridge_ready && admit;
 media_sector_rw_bridge3 #(.TIMEOUT_CYCLES(TIMEOUT_CYCLES*3+8192)) bridge(.clk(clk),.reset_n(reset_n),
  .mount_valid(mount_valid),.mount_present(mount_present),.mount_writable(mount_writable),.mount_unit(mount_unit),
  .mount_sectors(mount_sectors),.mount_epoch(mount_epoch),
  .req_valid(req_valid && admit),.req_write(req_write),.req_unit(req_unit),.req_lba(req_lba),.req_epoch(req_epoch),
  .req_ready(bridge_ready),.rsp_valid(rsp_valid),.rsp_error(bridge_error),.rsp_ready(rsp_ready),
  .read_addr(read_addr),.read_data(read_data),.write_addr(write_addr),.write_data(write_data),
  .pending(pending),.unit(worker_unit),.writing(writing),.lba(worker_lba),.epoch(worker_epoch),.token(token),
  .worker_read_addr(worker_read_addr),.worker_read_data(worker_read_data),.reply_valid(reply_valid),.reply_token(reply_token),.reply_error(worker_error),
  .data_valid(data_valid),.data_byte(data_byte),.packet_end(packet_end),.packet_bad(1'b0),.quarantined(bridge_quarantined),.completed(),.failed());
 mister_pcs86_image_rw_worker #(.TIMEOUT_CYCLES(TIMEOUT_CYCLES)) worker(.clk(clk),.reset_n(reset_n),
  .pending(pending),.writing(writing),.cancel(mount_valid && mount_unit==worker_unit),.img_mounted(img_mounted),
  .worker_read_addr(worker_read_addr),.worker_read_data(worker_read_data),.unit(worker_unit),.lba(worker_lba),.token(token),.idle(worker_idle),.quarantined(quarantined),
  .sd_rd(sd_rd),.sd_wr(sd_wr),.sd_buff_din(sd_buff_din),.sd_lba(sd_lba),.sd_ack(sd_ack),.sd_buff_wr(sd_buff_wr),.sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),
  .reply_valid(reply_valid),.reply_token(reply_token),.reply_error(worker_error),.data_valid(data_valid),.data_byte(data_byte),.packet_end(packet_end));
endmodule
