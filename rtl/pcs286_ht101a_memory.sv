// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Memory path of the PCS286 board (docs/chip-map.md):
// - pcs286_board_dram: DRAM fitted on the board (banks and chip depth);
// - palim_ht102_a20_gate (palimHeadland): CPU A20 gate of the HT102 data buffer;
// - palim_ht101a_rsel_decode (palimHeadland): HT101A memory decode selected by RSEL2..0,
//   which the board drives from keyboard controller P2 bits 7, 2 and 4.
// The memory configuration has no I/O register: every I/O request on this
// port is answered as unmapped (error 1).
module pcs286_ht101a_memory #(
    parameter integer RAM_MIB = 1,
    parameter RUNTIME_RAM = 0
) (
    input logic [2:0] ram_mib,
    input logic [2:0] rsel,
    input logic clk, reset,
    input logic req_valid,
    output wire req_ready,
    input logic req_write, req_word, req_debug,
    input logic [15:0] req_port, req_wdata,
    output logic rsp_valid,
    input logic rsp_ready,
    output wire [15:0] rsp_rdata,
    output wire [1:0] rsp_error,
    // Pure byte-route query. A 32-bit envelope detects illegal >24-bit inputs.
    input logic [31:0] route_address,
    input logic [1:0] route_requester, // 0 CPU, 1 DMA, 2 ISA master
    input logic [1:0] route_operation, // 0 READ, 1 WRITE, 2 FETCH
    input logic cpu_a20,
    output logic route_error,
    output logic [1:0] route_target, // 0 RAM, 1 firmware, 2 external, 3 open bus
    output logic [23:0] route_offset,
    output logic [14:0] route_contiguous,
    output logic route_writable,
    output wire route_timing_known
);
    wire bank1_fitted, chips_1m;
    wire [23:0] address;
    pcs286_board_dram #(.RAM_MIB(RAM_MIB), .RUNTIME_RAM(RUNTIME_RAM)) board_dram(
        .ram_mib(ram_mib), .bank1_fitted(bank1_fitted), .chips_1m(chips_1m)
    );
    assign req_ready = !reset && (!rsp_valid || rsp_ready);
    assign rsp_rdata = 16'h0000;
    assign rsp_error = 2'd1;
    wire unused_request = &{1'b0, req_write, req_word, req_debug, req_port, req_wdata};
    always_ff @(posedge clk)
        if (reset) rsp_valid <= 1'b0;
        else if (req_valid && req_ready) rsp_valid <= 1'b1;
        else if (rsp_ready) rsp_valid <= 1'b0;
    assign route_timing_known = 1'b0;
    palim_ht102_a20_gate a20_gate(
        .address_in(route_address[23:0]), .requester(route_requester), .cpu_a20(cpu_a20), .address(address)
    );
    palim_ht101a_rsel_decode decode(
        .route_address_high(route_address[31:24]), .address(address), .route_requester(route_requester),
        .route_operation(route_operation), .rsel(rsel), .bank1_fitted(bank1_fitted), .chips_1m(chips_1m),
        .route_error(route_error), .route_target(route_target), .route_offset(route_offset),
        .route_contiguous(route_contiguous), .route_writable(route_writable)
    );
endmodule
