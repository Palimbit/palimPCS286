// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). The BIOS of the MiSTer in the SDRAM.
//
// The words of the file go to the SDRAM (words FF0000h-FFFFFFh) as they
// arrive; there is no other copy in the FPGA. At each start of the machine the
// main memory is cleared and the BIOS is read whole and compared with the
// CRC-32 of the words that arrived. A difference gives failed and the machine
// does not start; loading the file again repairs it.
//
// reset_n is the reset of the machine. It never cuts an operation of the
// loader: what is in flight ends first, so that its answer is not taken for
// that of the next one, and words that arrive during a reset are stored. Only
// the loss of the clocks (physical_reset_n; memory_up is its copy in clk) stops it.
//
// The words come in order from 0 (pcs286_mister_bios), and word 0 begins a new
// file. host_wait asks the host to stop. A word lost in between changes the
// comparison of the next start.
`timescale 1ns/1ps
module pcs286_mister_rom_loader(input wire clk,physical_reset_n,memory_up,reset_n,initialized,
 input wire host_clk,host_write,input wire [15:0] host_word,host_data,output reg host_wait=0,
 output wire request,write,output wire [23:0] address,output wire [15:0] write_data,output wire [1:0] byte_mask,
 input wire ready,done,read_valid,input wire [2:0] read_index,input wire [15:0] read_data,
 output reg complete=0,failed=0);
 // Sixteen bits of the CRC-32 of IEEE 802.3, low bit first.
 function automatic [31:0] crc16(input [31:0] crc,input [15:0] data);
  integer i;reg [31:0] c;
  begin c=crc^{16'b0,data};for(i=0;i<16;i=i+1)c=c[0]?{1'b0,c[31:1]}^32'hedb88320:{1'b0,c[31:1]};crc16=c;end
 endfunction
 // ---- Host side: sixteen words between the two clocks.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [2:0] host_start=0;
 always @(posedge host_clk or negedge physical_reset_n)
  if(!physical_reset_n)host_start<=0;else host_start<={host_start[1:0],1'b1};
 // Registers, not a memory block: the Timing Analyzer reports no path through
 // the contents of one, and this crossing has to be measured (pcs286.sdc).
 (* ramstyle="logic" *) reg [16:0] queue[0:15];
 reg [4:0] put=0,put_gray=0,taken_gray=0;reg [31:0] expected=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [4:0] put_sync0=0,put_sync1=0,taken_sync0=0,taken_sync1=0;
 function automatic [4:0] binary(input [4:0] g);binary={g[4],^g[4:3],^g[4:2],^g[4:1],^g};endfunction
 wire [4:0] held=put-binary(taken_sync1);wire [4:0] put_next=put+1'b1;
 always @(posedge host_clk)if(host_write)queue[put[3:0]]<={host_word==0,host_data};
 always @(posedge host_clk)
  if(!host_start[2])begin put<=0;put_gray<=0;taken_sync0<=0;taken_sync1<=0;expected<=0;host_wait<=0;end
  else begin
   taken_sync0<=taken_gray;taken_sync1<=taken_sync0;host_wait<=held>=8;
   if(host_write&&!held[4])begin put<=put_next;put_gray<=put_next^{1'b0,put_next[4:1]};end
   if(host_write)expected<=crc16(host_word==0?32'hffffffff:expected,host_data);
  end
 // ---- Memory side.
 localparam TAKE=0,STORE=1,STORE_WAIT=2,CLEAR=3,CLEAR_WAIT=4,READ=5,READ_WAIT=6,CHECK=7;
 localparam [23:0] CLEAR_END=24'h21ffff,ROM_BASE=24'hff0000;
 reg [2:0] state=TAKE;reg [4:0] taken=0;reg [16:0] head=0;reg head_valid=0;
 reg [23:0] place=0;reg [15:0] stored=0;reg [31:0] crc=0;reg [3:0] beats=0;reg bad=0,cleared=0;
 // stale: the operation in flight belongs to the start before a reset.
 reg stale=0,beat=0;reg [15:0] beat_data=0;
 wire [4:0] taken_next=taken+1'b1;wire waiting=put_sync1!=taken_gray;
 assign request=initialized&&(state==STORE||state==CLEAR||state==READ);
 assign write=state!=READ;
 assign address=state==STORE?{ROM_BASE[23:16],stored}:place;
 assign write_data=state==STORE?head[15:0]:16'b0;
 assign byte_mask=2'b00;
 always @(posedge clk)begin
  put_sync0<=put_gray;put_sync1<=put_sync0;beat_data<=read_data;
  if(!memory_up)begin
   state<=TAKE;taken<=0;taken_gray<=0;head<=0;head_valid<=0;place<=0;stored<=0;crc<=0;beats<=0;bad<=0;cleared<=0;
   complete<=0;failed<=0;put_sync0<=0;put_sync1<=0;stale<=0;beat<=0;
  end else begin
   beat<=read_valid&&state==READ_WAIT&&!stale;if(beat)crc<=crc16(crc,beat_data);
   case(state)
    // Between operations: first the words of the host, then the start.
    TAKE:begin stale<=0;if(!complete&&head_valid)begin stored<=head[16]?16'd0:stored+1'b1;head_valid<=0;state<=STORE;end
     else if(!complete&&waiting)begin
      head<=queue[taken[3:0]];head_valid<=1;taken<=taken_next;taken_gray<=taken_next^{1'b0,taken_next[4:1]};
     end else if(reset_n&&!complete&&!failed)begin beats<=0;state<=cleared?READ:CLEAR;end end
    STORE:if(request&&ready)state<=STORE_WAIT;
    STORE_WAIT:if(done)state<=TAKE;
    CLEAR:if(request&&ready)state<=CLEAR_WAIT;
    CLEAR_WAIT:if(done)begin
     state<=TAKE;
     if(!stale)begin
      if(place==CLEAR_END)begin cleared<=1;place<=ROM_BASE;end
      else begin place<=place+1'b1;if(!waiting)state<=CLEAR;end
     end
    end
    READ:if(request&&ready)state<=READ_WAIT;
    READ_WAIT:begin
     if(read_valid)begin
      if(!stale&&(beats>=8||read_index!=beats[2:0]))bad<=1;
      beats<=beats+1'b1;
     end
     if(done)begin
      state<=TAKE;
      if(!stale)begin
       if(read_valid||beats!=8)bad<=1;
       place<=place+24'd8;if(place[15:3]==13'h1fff)state<=CHECK;
      end
     end
    end
    CHECK:begin if(bad||crc!=expected)failed<=1;else complete<=1;state<=TAKE;end
    default:state<=TAKE;
   endcase
   // The machine in reset: everything starts again after the operation in flight.
   if(!reset_n)begin
    complete<=0;failed<=0;cleared<=0;place<=0;crc<=32'hffffffff;bad<=0;stale<=1;beat<=0;
    if(state==CHECK)state<=TAKE;
   end
  end
 end
endmodule
