// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). MiSTer SDRAM engine for a fast,
// CPU-synchronous memory clock. Same client contract as the 28 MHz BL8
// controller it replaces: sequential BL8 reads aligned to eight
// halfwords, single writes (MRS A9=1), bank closed after every transaction.
// CAS latency is a parameter. At 96 MHz it is 3: tAC is 5.4 ns instead of
// 6.0, and the first fit showed the CL2 read window about 0.5 ns too narrow
// across the slow-setup and fast-hold corners. The extra clock only costs a
// read that misses the CPU-side line store.
//
// Every pad is driven from a register and DQ is captured in a register, so
// the XS-DS 2.9/3.0 pin rule is applied before the output stage: A12:A11
// carry the byte masks whenever RAS is high. Commands change on the rising
// edge of clk. The forwarded SDRAM clock is a phase-shifted copy supplied by
// the PLL; READ_CAPTURE counts fabric edges from the READ command register
// to the register that holds the first beat.
//
// Cycle counts are derived from CLOCK_MHZ with the limits of the AS4C32M16SB-7
// (data sheet Rev. 1.4, table 16: tRCD/tRP 21 ns, tRAS 42 ns, tRC/tRFC 63 ns)
// and tWR 2 clocks. This is a design envelope, not a timing certification of
// a particular module.
`timescale 1ns/1ps
module pcs286_mister_sdram96 #(
 parameter integer CLOCK_MHZ=96,CAS=3,READ_CAPTURE=CAS+1,XS_DS_PINS=1,
 parameter integer INIT_CYCLES=CLOCK_MHZ*210,
 // 8192 rows in 64 ms is one refresh every 7.8 us; leave room for one burst.
 parameter integer REFRESH_CYCLES=(CLOCK_MHZ*25)/4
)(
 input wire clk,reset_n,request,write,
 input wire [23:0] word_address,input wire [15:0] write_data,input wire [1:0] byte_mask,
 output wire ready,output reg initialized=0,done=0,
 output reg read_valid=0,output reg [2:0] read_index=0,output reg [15:0] read_data=0,
 output reg [12:0] dram_addr=0,output reg [1:0] dram_ba=0,dram_dqm=3,
 output wire dram_cke,dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n,
 inout wire [15:0] dram_dq
);
 function automatic integer cycles(input integer tenths_ns);
  cycles=(tenths_ns*CLOCK_MHZ+9999)/10000;
 endfunction
 localparam integer RCD=cycles(210)<2?2:cycles(210),RP=cycles(210)<2?2:cycles(210);
 localparam integer RAS=cycles(420),RFC=cycles(630),RC=cycles(630),WR=2,MRD=2;
 // Edge numbers after the ACTIVATE register (edge 0).
 localparam integer READ_AT=RCD,FIRST_BEAT=READ_AT+READ_CAPTURE,LAST_BEAT=FIRST_BEAT+7;
 // PRECHARGE no earlier than the SDRAM edge that launches the last beat.
 localparam integer READ_PRE_MIN=READ_AT+CAS-1+7;
 localparam integer READ_PRE=READ_PRE_MIN>RAS?READ_PRE_MIN:RAS;
 localparam integer READ_END_MIN=LAST_BEAT+1,READ_RP_END=READ_PRE+RP-1;
 localparam integer READ_END=READ_END_MIN>READ_RP_END?READ_END_MIN:READ_RP_END;
 localparam integer WRITE_AT=RCD,WRITE_PRE_MIN=WRITE_AT+1+WR;
 localparam integer WRITE_PRE=WRITE_PRE_MIN>RAS?WRITE_PRE_MIN:RAS;
 localparam integer WRITE_RP_END=WRITE_PRE+RP-1,WRITE_RC_END=RC-1;
 localparam integer WRITE_END=WRITE_RP_END>WRITE_RC_END?WRITE_RP_END:WRITE_RC_END;
 localparam integer DELAY_BITS=$clog2(INIT_CYCLES+1),AGE_BITS=$clog2(REFRESH_CYCLES+2);
 localparam [3:0] NOP=4'b0111,ACTIVE=4'b0011,READ=4'b0101,WRITE=4'b0100,PRECHARGE=4'b0010,REFRESH=4'b0001,MODE=4'b0000;
 localparam BOOT=0,INIT_PRE=1,INIT_REF=2,INIT_MODE=3,IDLE=4,RUN=5,REF_WAIT=6;
 reg [2:0] state=BOOT;reg [3:0] command=NOP;
 reg [DELAY_BITS-1:0] delay=0;reg [AGE_BITS-1:0] refresh_age=0;reg refresh_due=0;
 reg [3:0] init_refs=0;reg [5:0] step=0;
 reg [23:0] address=0;reg [15:0] data=0,dq_pad=0;reg [1:0] mask=0;reg saved_write=0,drive=0;
 assign {dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n}=command;
 assign dram_cke=1'b1;
 // dq_pad, drive, command, address and mask registers feed pads only and have
 // no enable or feedback, so each can sit in its I/O cell.
 assign dram_dq=drive?dq_pad:16'hzzzz;
 // refresh_due is refresh_age>=REFRESH_CYCLES, kept in a register: it rises with
 // the count and both are cleared together.
 assign ready=reset_n&&initialized&&state==IDLE&&!refresh_due;
`ifdef PCS286_MISTER_SIM
 // Negative control only: leave the XS-DS mask rule out of the pad stage.
 integer unadapted_pins=0;
 initial if($value$plusargs("badpins=%d",unadapted_pins))begin end
 wire adapt=XS_DS_PINS!=0&&unadapted_pins==0;
`else
 wire adapt=XS_DS_PINS!=0;
`endif
 reg [3:0] c;reg [12:0] a;reg [1:0] m;
 always @(posedge clk)begin
  // Unconditional pad capture; read_valid qualifies it one cycle later.
  read_data<=dram_dq;dq_pad<=data;
  c=NOP;a=0;m=initialized?2'b00:2'b11;
  if(!reset_n)begin
   state<=BOOT;delay<=INIT_CYCLES-1;initialized<=0;drive<=0;dram_ba<=0;
   done<=0;read_valid<=0;read_index<=0;refresh_age<=0;refresh_due<=0;init_refs<=0;step<=0;
   a=0;m=2'b11;
  end else begin
   drive<=0;done<=0;read_valid<=0;
   if(initialized&&!refresh_due)begin refresh_age<=refresh_age+1'b1;refresh_due<=refresh_age==REFRESH_CYCLES-1;end
   if(delay!=0)delay<=delay-1'b1;
   else case(state)
    BOOT:begin c=PRECHARGE;a=13'h400;delay<=RP-1;state<=INIT_PRE;end
    INIT_PRE:begin c=REFRESH;init_refs<=1;delay<=RFC-1;state<=INIT_REF;end
    INIT_REF:
     if(init_refs<8)begin c=REFRESH;init_refs<=init_refs+1'b1;delay<=RFC-1;end
     else begin c=MODE;a=CAS==3?13'h233:13'h223;dram_ba<=0;delay<=MRD-1;state<=INIT_MODE;end
    INIT_MODE:begin initialized<=1;refresh_age<=0;refresh_due<=0;state<=IDLE;end
    IDLE:
     if(refresh_due)begin c=REFRESH;refresh_age<=0;refresh_due<=0;delay<=RFC-1;state<=REF_WAIT;end
     else if(request)begin
      address<=word_address;data<=write_data;mask<=byte_mask;saved_write<=write;
      dram_ba<=word_address[23:22];c=ACTIVE;a=word_address[21:9];step<=1;state<=RUN;
     end
    RUN:begin
     step<=step+1'b1;
     if(saved_write)begin
      if(step==WRITE_AT)begin c=WRITE;a={4'b0,address[8:0]};m=mask;drive<=1;end
      if(step==WRITE_PRE)begin c=PRECHARGE;a=13'h400;end
      if(step==WRITE_END)begin done<=1;state<=IDLE;end
     end else begin
      if(step==READ_AT)begin c=READ;a={4'b0,address[8:0]};end
      if(step==READ_PRE)begin c=PRECHARGE;a=13'h400;end
      if(step>=FIRST_BEAT&&step<=LAST_BEAT)begin read_valid<=1;read_index<=3'(step-FIRST_BEAT);end
      if(step==READ_END)begin done<=1;state<=IDLE;end
     end
    end
    REF_WAIT:state<=IDLE;
    default:begin state<=BOOT;initialized<=0;delay<=INIT_CYCLES-1;end
   endcase
  end
  command<=c;
  // c[2] is RAS#. With RAS high the board reads A12:A11 as the byte masks.
  dram_addr<=adapt&&c[2]?{m,a[10:0]}:a;
  dram_dqm<=adapt&&!c[2]?a[12:11]:m;
 end
endmodule
