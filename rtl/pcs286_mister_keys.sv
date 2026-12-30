// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Reuse the acknowledged byte transport.
module pcs286_mister_keys(input wire host_clk,cpu_clk,reset_n,guest_ready,osd_active,
 input wire [10:0] ps2_key,output wire key_valid,input wire key_ready,
 output wire [7:0] key_data,output wire overflow);
 // Menu reset originates in CPU48. Assert immediately, release in HOST;
 // its level must not feed VIDEO-clock FIFO data/control directly.
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] host_release=0;
 always @(posedge host_clk or negedge reset_n)
  if(!reset_n)host_release<=0;else host_release<={host_release[0],1'b1};
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] ready_sync=0;
 always @(posedge host_clk)if(!host_release[1])ready_sync<=0;else ready_sync<={ready_sync[0],guest_ready};
 wire raw_valid,raw_ready;wire [7:0] raw_data;
 mister_key_stream source(.clk(host_clk),.reset_n(host_release[1]),.enabled(ready_sync[1]&&!osd_active),.ps2_key(ps2_key),
  .valid(raw_valid),.ready(raw_ready),.data(raw_data),.overflow(overflow));
 reg accepted=0;
 always @(posedge cpu_clk)if(!reset_n)accepted<=0;else accepted<=key_valid&&key_ready;
 pcs286_backend_cdc crossing(.reset_n(reset_n),.src_clk(host_clk),.dst_clk(cpu_clk),
  .req_valid(raw_valid),.req_ready(raw_ready),.req_write(1'b1),.req_target(2'b0),.req_offset(24'b0),.req_data(raw_data),
  .rsp_valid(),.rsp_ready(1'b1),.rsp_error(),.rsp_data(),.m_valid(key_valid),.m_ready(key_ready),
  .m_write(),.m_target(),.m_offset(),.m_data(key_data),.m_rsp(accepted),.m_error(1'b0),.m_rdata(8'b0),.src_up(),.dst_up());
endmodule
