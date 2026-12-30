// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit)
// A DMA device on the board's DRQ/DACK lines that hands over one unit at a
// time: the device port of pcs286_system (an ISA card's DMA, or a board
// self-test). A unit names its channel; the port raises that DRQ and holds
// it until the DACK cycle of the channel, as a device must (GC101 p.6: DRQ
// "should be held High until the corresponding DACK signal goes Active").
// The cycle's type decides the direction, not the unit: a write transfer
// takes the unit's data to memory, a read transfer returns memory's data in
// the response, a verify moves nothing. The response follows the end of the
// cycle with its T/C and memory error. No timescale.
// - Channel 4 has no DRQ line (the internal cascade): a unit for it is
//   answered at once with error 1, as is a unit for a channel of
//   RESERVED_CHANNELS, whose DRQ and DACK belong to another device (channel
//   2, the floppy controller; a card's channel on the I/O channel).
// - A DACK cycle of a channel this port does not hold reads FFFFh: nothing
//   drives the data bus.
module pcs286_dma_device_port #(
 // Channels another device owns, one bit per channel (0 = none).
 parameter [7:0] RESERVED_CHANNELS=8'h00
)(
 input wire clk,reset,
 input wire dev_valid,output wire dev_ready,input wire [2:0] dev_channel,
 /* verilator lint_off UNUSEDSIGNAL */
 input wire dev_to_memory,
 /* verilator lint_on UNUSEDSIGNAL */
 input wire [15:0] dev_wdata,
 output reg dev_rsp_valid,input wire dev_rsp_ready,output reg [15:0] dev_rdata,output reg [2:0] dev_error,output reg dev_tc,
 output wire [7:0] dreq,
 input wire cycle_valid,input wire [2:0] cycle_channel,input wire [1:0] cycle_type,input wire [15:0] cycle_wdata,
 output wire cycle_done,output wire [15:0] cycle_rdata,
 input wire end_valid,input wire [2:0] end_channel,input wire end_tc,input wire [2:0] end_error
);
 reg held,served;reg [2:0] channel;reg [15:0] data,returned;
 wire mine=held&&cycle_channel==channel;
 assign dev_ready=!reset&&!held&&!dev_rsp_valid;
 assign dreq=held&&!served ? 8'b1<<channel:8'b0;
 assign cycle_done=cycle_valid;
 assign cycle_rdata=mine?data:16'hffff;
 always @(posedge clk)begin
  if(reset)begin
   held<=0;served<=0;channel<=0;data<=0;returned<=0;dev_rsp_valid<=0;dev_rdata<=0;dev_error<=0;dev_tc<=0;
  end else begin
   if(dev_rsp_valid&&dev_rsp_ready)dev_rsp_valid<=0;
   if(dev_valid&&dev_ready)begin
    if(dev_channel==3'd4||RESERVED_CHANNELS[dev_channel])begin
     dev_rsp_valid<=1;dev_rdata<=0;dev_error<=1;dev_tc<=0;
    end else begin held<=1;served<=0;channel<=dev_channel;data<=dev_wdata;returned<=0;end
   end
   if(cycle_valid&&mine&&!served)begin served<=1;returned<=cycle_type==2'b10 ? cycle_wdata:16'h0000;end
   // The end of a DACK cycle of the held channel completes the unit, also a
   // read transfer whose memory side failed before the device was reached.
   if(end_valid&&held&&end_channel==channel)begin
    held<=0;served<=0;dev_rsp_valid<=1;dev_rdata<=returned;dev_error<=end_error;dev_tc<=end_tc;
   end
  end
 end
endmodule
