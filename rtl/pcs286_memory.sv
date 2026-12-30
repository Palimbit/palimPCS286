// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// One serialized configuration/memory owner. Register I/O cannot change a route
// between preflight and completion, including while a reply is held.
module pcs286_memory #(parameter RAM_MIB=1,ALLOW_EXTERNAL=0,RUNTIME_RAM=0,
 // pcs286_memory_port COMPACT.
 COMPACT=0)(
 // MiB on the board: 0 (512 KiB), 1, 2, 4. 5: 4 on the board and a memory card
 // in a slot, which answers at every address from 1 MiB up that the HT101A
 // leaves to the I/O channel, up to the BIOS at FE0000h.
 input wire [2:0] ram_mib,
 // HT101A RSEL2..0 (keyboard controller P2 bits 7, 2, 4).
 input wire [2:0] rsel,
 input wire clk,reset,
 input wire io_valid,output wire io_ready,
 input wire io_write,io_word,io_debug,input wire [15:0] io_port,io_wdata,
 output wire io_rsp_valid,input wire io_rsp_ready,
 output wire [15:0] io_rdata,output wire [1:0] io_error,
 input wire req_valid,output wire req_ready,
 input wire req_word,req_write,req_fetch,input wire [31:0] req_address,
 input wire [15:0] req_wdata,input wire [1:0] req_requester,input wire req_a20,
 input wire hold_request,lock_active,output wire hold_ack,output wire busy,
 output wire rsp_valid,input wire rsp_ready,output wire [15:0] rsp_rdata,
 output wire [2:0] rsp_error,output wire [1:0] rsp_completed,rsp_attempted,
 output wire backend_valid,input wire backend_ready,
 output wire [1:0] backend_target,output wire [23:0] backend_offset,
 output wire backend_write,output wire [7:0] backend_wdata,
 input wire backend_rsp_valid,output wire backend_rsp_ready,
 input wire backend_error,input wire [7:0] backend_rdata,
 // With COMPACT 3: a word in one request, its second byte on these.
 output wire backend_word,output wire [7:0] backend_wdata_high,input wire [7:0] backend_rdata_high
);
 wire raw_io_ready,raw_mem_ready,raw_hold_ack;
 wire allow_io=!busy && (!hold_request || lock_active);
 wire allow_mem=!io_valid && !io_rsp_valid;
 assign io_ready=allow_io && raw_io_ready;
 assign req_ready=allow_mem && raw_mem_ready;
 assign hold_ack=raw_hold_ack && !io_rsp_valid;
 wire [31:0] route_address;wire [1:0] route_requester,route_operation,route_target;
 wire cpu_a20,route_error,route_writable,route_timing_known;
 wire [23:0] route_offset;wire [14:0] route_contiguous;
 wire card=RUNTIME_RAM!=0&&ram_mib[2]&&ram_mib[0];
 wire [1:0] memory_target=card&&route_target==2&&route_offset[23:20]!=0?2'd0:route_target;
 pcs286_ht101a_memory #(.RAM_MIB(RAM_MIB),.RUNTIME_RAM(RUNTIME_RAM)) mapper(.ram_mib({ram_mib[2:1],ram_mib[0]&&!ram_mib[2]}),.rsel(rsel),
  .clk(clk),.reset(reset),.req_valid(io_valid&&allow_io),.req_ready(raw_io_ready),
  .req_write(io_write),.req_word(io_word),.req_debug(io_debug),.req_port(io_port),.req_wdata(io_wdata),
  .rsp_valid(io_rsp_valid),.rsp_ready(io_rsp_ready),.rsp_rdata(io_rdata),.rsp_error(io_error),
  .route_address(route_address),
  .route_requester(route_requester),.route_operation(route_operation),.cpu_a20(cpu_a20),
  .route_error(route_error),.route_target(route_target),.route_offset(route_offset),
  .route_contiguous(route_contiguous),.route_writable(route_writable),.route_timing_known(route_timing_known));
 pcs286_memory_port #(.ALLOW_EXTERNAL(ALLOW_EXTERNAL),.COMPACT(COMPACT)) transport(
  .clk(clk),.reset(reset),.req_valid(req_valid&&allow_mem),.req_ready(raw_mem_ready),
  .req_word(req_word),.req_write(req_write),.req_fetch(req_fetch),.req_address(req_address),
  .req_wdata(req_wdata),.req_requester(req_requester),.req_a20(req_a20),
  .hold_request(hold_request),.lock_active(lock_active),.hold_ack(raw_hold_ack),.busy(busy),
  .rsp_valid(rsp_valid),.rsp_ready(rsp_ready),.rsp_rdata(rsp_rdata),.rsp_error(rsp_error),
  .rsp_completed(rsp_completed),.rsp_attempted(rsp_attempted),
  .route_address(route_address),.route_requester(route_requester),.route_operation(route_operation),
  .cpu_a20(cpu_a20),.route_error(route_error),.route_target(memory_target),.route_offset(route_offset),
  .route_contiguous(route_contiguous),.route_writable(route_writable),
  .backend_valid(backend_valid),.backend_ready(backend_ready),.backend_target(backend_target),
  .backend_offset(backend_offset),.backend_write(backend_write),.backend_wdata(backend_wdata),
  .backend_rsp_valid(backend_rsp_valid),.backend_rsp_ready(backend_rsp_ready),
  .backend_error(backend_error),.backend_rdata(backend_rdata),
  .backend_word(backend_word),.backend_wdata_high(backend_wdata_high),.backend_rdata_high(backend_rdata_high));
endmodule
