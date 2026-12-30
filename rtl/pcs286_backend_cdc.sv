// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Byte-backend payload over existing CDC.
`timescale 1ns/1ps
module pcs286_backend_cdc(input wire reset_n,src_clk,dst_clk,
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output reg rsp_valid=0,input wire rsp_ready,output reg rsp_error=0,output reg [7:0] rsp_data=0,
 output wire m_valid,input wire m_ready,output wire m_write,output wire [1:0] m_target,
 output wire [23:0] m_offset,output wire [7:0] m_data,
 input wire m_rsp,m_error,input wire [7:0] m_rdata,output wire src_up,dst_up);
 wire s_ready,s_rsp,s_error;wire [15:0] s_rdata,m_payload;
 wire unused_io,unused_inta;wire [1:0] unused_be;wire [19:0] m_low;
 reg pending=0;
 assign req_ready=src_up&&!pending&&!rsp_valid&&s_ready;
 assign m_offset={m_payload[15:12],m_low};assign m_target=m_payload[11:10];assign m_data=m_payload[7:0];
 // This is a generic41-bit held payload. Spare upper data bits carry the
 // backend's high address/target; no CPU address bit is truncated at the CDC.
 pcs86_bios_transaction_cdc transfer(.reset_n(reset_n),.src_clk(src_clk),.dst_clk(dst_clk),
  .s_req_valid(req_valid&&!pending&&!rsp_valid),.s_req_io(1'b0),.s_req_write(req_write),.s_req_inta(1'b0),
  .s_req_addr(req_offset[19:0]),.s_req_data({req_offset[23:20],req_target,2'b0,req_data}),.s_req_be(2'b01),
  .s_req_ready(s_ready),.s_rsp_valid(s_rsp),.s_rsp_error(s_error),.s_rsp_data(s_rdata),
  .m_req_valid(m_valid),.m_req_io(unused_io),.m_req_write(m_write),.m_req_inta(unused_inta),.m_req_addr(m_low),.m_req_data(m_payload),.m_req_be(unused_be),
  .m_req_ready(m_ready),.m_rsp_valid(m_rsp),.m_rsp_error(m_error),.m_rsp_data({8'b0,m_rdata}),.src_up(src_up),.dst_up(dst_up));
 always @(posedge src_clk or negedge src_up)begin
  if(!src_up)begin pending<=0;rsp_valid<=0;rsp_error<=0;rsp_data<=0;end
  else begin
   if(req_valid&&req_ready)pending<=1;
   if(s_rsp&&pending)begin rsp_valid<=1;rsp_error<=s_error;rsp_data<=s_rdata[7:0];end
   if(rsp_valid&&rsp_ready)begin rsp_valid<=0;pending<=0;end
  end
 end
endmodule
