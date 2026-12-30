// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// FDC A0/B1/XTA2 read/write mailboxes and fair service-clock arbitration.
// Common reset must reset every peer including worker; client reset only drains.
module pcs86_media_sector_rw_fabric3 #(parameter UPLOAD_TIMEOUT_CYCLES=50000000)(
 input wire reset_n,client_clk,service_clk,input wire [2:0] client_reset_n,
 input wire [2:0] s_req_valid,s_req_write,input wire [95:0] s_req_lba,s_req_epoch,
 output wire [2:0] s_req_ready,input wire [2:0] s_write_valid,
 input wire [26:0] s_write_index,input wire [23:0] s_write_data,output wire [2:0] s_write_ready,
 output wire [2:0] s_rsp_valid,output wire [11:0] s_rsp_error,input wire [2:0] s_rsp_ready,
 input wire [26:0] s_read_addr,output wire [23:0] s_read_data,
 output wire [2:0] s_mount_valid,s_mount_present,s_mount_writable,
 output wire [95:0] s_mount_sectors,s_mount_epoch,
 output wire m_req_valid,m_req_write,output wire [1:0] m_req_unit,output wire [31:0] m_req_lba,m_req_epoch,
 input wire m_req_ready,m_rsp_valid,input wire [3:0] m_rsp_error,output wire m_rsp_ready,
 output wire [8:0] m_read_addr,input wire [7:0] m_read_data,
 input wire [8:0] m_write_addr,output wire [7:0] m_write_data,
 input wire mount_valid,mount_present,mount_writable,input wire [1:0] mount_unit,
 input wire [31:0] mount_sectors,mount_epoch
);
 wire [2:0] req,wr,ready,rsp,ack;wire [95:0] lba,epoch;wire [11:0] error;
 wire [26:0] read_addr,write_addr;wire [23:0] read_data,write_data;
 genvar n;
 generate for(n=0;n<3;n=n+1)begin:slot
  pcs86_sector_rw_cdc3 #(.UNIT(n),.UPLOAD_TIMEOUT_CYCLES(UPLOAD_TIMEOUT_CYCLES)) mailbox(
   .reset_n(reset_n),.client_clk(client_clk),.service_clk(service_clk),.client_reset_n(client_reset_n[n]),
   .s_req_valid(s_req_valid[n]),.s_req_write(s_req_write[n]),.s_req_lba(s_req_lba[32*n+:32]),
   .s_req_epoch(s_req_epoch[32*n+:32]),.s_req_ready(s_req_ready[n]),
   .s_write_valid(s_write_valid[n]),.s_write_index(s_write_index[9*n+:9]),
   .s_write_data(s_write_data[8*n+:8]),.s_write_ready(s_write_ready[n]),
   .s_rsp_valid(s_rsp_valid[n]),.s_rsp_error(s_rsp_error[4*n+:4]),.s_rsp_ready(s_rsp_ready[n]),
   .s_read_addr(s_read_addr[9*n+:9]),.s_read_data(s_read_data[8*n+:8]),
   .s_mount_valid(s_mount_valid[n]),.s_mount_present(s_mount_present[n]),
   .s_mount_writable(s_mount_writable[n]),.s_mount_sectors(s_mount_sectors[32*n+:32]),.s_mount_epoch(s_mount_epoch[32*n+:32]),
   .m_req_valid(req[n]),.m_req_write(wr[n]),.m_req_lba(lba[32*n+:32]),.m_req_epoch(epoch[32*n+:32]),.m_req_ready(ready[n]),
   .m_rsp_valid(rsp[n]),.m_rsp_error(error[4*n+:4]),.m_rsp_ready(ack[n]),
   .m_read_addr(read_addr[9*n+:9]),.m_read_data(read_data[8*n+:8]),
   .m_write_addr(write_addr[9*n+:9]),.m_write_data(write_data[8*n+:8]),
   .mount_valid(mount_valid),.mount_unit(mount_unit),.mount_present(mount_present),.mount_writable(mount_writable),
   .mount_sectors(mount_sectors),.mount_epoch(mount_epoch));
 end endgenerate
 pcs86_sector_rw_arbiter3 arbiter(.clk(service_clk),.reset_n(reset_n),
  .s_req_valid(req),.s_req_write(wr),.s_req_lba(lba),.s_req_epoch(epoch),.s_req_ready(ready),
  .s_rsp_valid(rsp),.s_rsp_error(error),.s_rsp_ready(ack),.s_read_addr(read_addr),.s_read_data(read_data),
  .s_write_addr(write_addr),.s_write_data(write_data),
  .m_req_valid(m_req_valid),.m_req_unit(m_req_unit),.m_req_write(m_req_write),.m_req_lba(m_req_lba),
  .m_req_epoch(m_req_epoch),.m_req_ready(m_req_ready),.m_rsp_valid(m_rsp_valid),.m_rsp_error(m_rsp_error),
  .m_rsp_ready(m_rsp_ready),.m_read_addr(m_read_addr),.m_read_data(m_read_data),.m_write_addr(m_write_addr),.m_write_data(m_write_data));
endmodule
