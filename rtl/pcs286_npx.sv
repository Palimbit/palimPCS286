// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// The 80287 socket of the PCS 286 and the GC101 functions that serve it
// (pcs286_system NPX_PRESENT; docs/npx-80287.md). Sources:
//  [G] G2 GC101/GC102 data sheet, February 1988 (PDF page numbers): /NPCS,
//      the numeric processor chip select, ties to NPS1 of the 80287 (PDF 8);
//      /BUSY is the input from the BUSY output of the 80287 and /BUSY286 the
//      output to the busy input of the CPU (PDF 5); /ERROR is active when the
//      80287 has an unmasked error condition (PDF 6); RESET287 resets the
//      80287 (PDF 9); PROCCLK clocks the CPU and the numeric processor
//      (PDF 8); the 8259A pair takes the numeric processor among its
//      interrupt sources (PDF 2).
//  [A] IBM 5170 Technical Reference 6280070: F0h clear math coprocessor busy,
//      F1h reset math coprocessor, F8h-FFh math coprocessor (p.1-37); "the
//      -busy signal will be latched if the coprocessor asserts its -error
//      signal while it is busy", an 8-bit OUT to F0h clears the latch and an
//      8-bit OUT to F1h resets the coprocessor (p.1-39).
//  [I] Intel 80287 data sheet 210920-008, Fig. 4A p.3-123 and p.3-122: NPS2
//      high, CMD0 = A1, CMD1 = A2, NPRD#/NPWR# from the I/O read and write
//      commands; the 80286 uses 00F8h, 00FAh and 00FCh.
// [G] lists the GC101 pins but not the logic between them; the latch rule is
// the one of [A]. IRQ13 is the latch output, so OUT F0h also ends the
// request (unknown: [G] names only the source). RESET287 follows the board
// reset and OUT F1h (unknown: [G] does not say what drives it). The 80286
// ERROR input stays at its pull-up: no GC101 pin drives it.
// Each I/O cycle of 00F8h-00FFh is one strobe of STROBE clocks with the
// chip select, CMD1/CMD0 and, for a write, the data held throughout; the
// cycle ends one clock after the strobe. A byte cycle at an odd port uses
// D15-D8 (the bytes the 80287 does not drive read FFh).
// The 80287 runs on every clock of clk (the service clock of palim80287);
// it keeps the 80286 data channel window only with at least four clocks per
// processor clock (CE_RATIO, the spacing of cpu_ce).
module pcs286_npx #(parameter integer CE_RATIO=4,STROBE=2)(
 input wire clk,reset,cpu_ce,
 // I/O cycles of 00F8h-00FFh (/NPCS).
 input wire sel,io_valid,io_write,io_word,input wire [2:0] io_port,input wire [15:0] io_wdata,
 output wire ready,output reg rsp_valid=0,input wire rsp_ready,output reg [15:0] rdata=16'hffff,
 // Byte writes to F0h (clear busy) and F1h (reset the 80287).
 input wire clear_busy,reset_287,
 // To and from the 80286: /BUSY286, PEREQ, PEACK#; IRQ13 to the slave 8259A.
 output wire busy286_n,pereq,input wire peack_n,
 output wire irq13,
 // Observation only: the 80287 pins and its protocol check.
 output wire npx_busy_n,npx_error_n,npx_protocol_fault
);
 localparam [1:0] IDLE=2'd0,STROBE_LOW=2'd1,RECOVER=2'd2;
 reg [1:0] state=IDLE;reg [3:0] count=0;
 reg nps1_n=1,npwr_n=1,nprd_n=1,odd=0;reg [1:0] cmd=0;reg [15:0] data_in=16'hffff;
 wire [15:0] data_out;
 assign ready=state==IDLE&&!rsp_valid;
 always @(posedge clk)begin
  if(reset)begin state<=IDLE;count<=0;nps1_n<=1;npwr_n<=1;nprd_n<=1;odd<=0;cmd<=0;data_in<=16'hffff;rsp_valid<=0;rdata<=16'hffff;end
  else begin
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   case(state)
    IDLE:if(sel&&io_valid&&ready)begin
     nps1_n<=0;cmd<={io_port[2],io_port[1]};odd<=io_port[0]&&!io_word;
     data_in<=io_port[0]&&!io_word?{io_wdata[7:0],8'hff}:io_wdata;
     npwr_n<=!io_write;nprd_n<=io_write;count<=4'(STROBE-1);state<=STROBE_LOW;
    end
    STROBE_LOW:if(count==0)begin
     if(!nprd_n)rdata<=odd?{8'hff,data_out[15:8]}:data_out;
     npwr_n<=1;nprd_n<=1;state<=RECOVER;
    end else count<=count-4'd1;
    RECOVER:begin nps1_n<=1;rsp_valid<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
 // The busy latch of [A]: set when the 80287 asserts ERROR# while BUSY# is
 // active, cleared by OUT F0h; it holds /BUSY286 active and requests IRQ13.
 // It is set by the assertion of ERROR#, not by its level: ERROR# stays
 // active until FNCLEX, which the 80287 executes with BUSY# active.
 reg busy_latch=0,error_q=1;
 always @(posedge clk)error_q<=reset||npx_error_n;
 always @(posedge clk)if(reset||clear_busy)busy_latch<=0;
  else if(error_q&&!npx_error_n&&!npx_busy_n)busy_latch<=1;
 assign busy286_n=npx_busy_n&&!busy_latch;
 assign irq13=busy_latch;
 // RESET287: the board reset and OUT F1h, held for four clocks.
 reg [2:0] reset_count=0;
 always @(posedge clk)if(reset)reset_count<=0;
  else if(reset_287)reset_count<=3'd4;
  else if(reset_count!=0)reset_count<=reset_count-3'd1;
 wire reset_npx=reset||reset_count!=0;
 wire data_oe,protected_mode,memory_faulted;wire [2:0] stack_top;
 wire [15:0] tag_word,control_word,status_word,pm_ip,pm_cs,pm_offset,pm_selector;
 wire [19:0] instruction_address,operand_address;wire [10:0] instruction_opcode;
 palim80287 #(.EXPERIMENTAL_F2XM1(1'b1),.EXPERIMENTAL_FPTAN(1'b1),.EXPERIMENTAL_LOGARITHM(1'b1),
  .EXPERIMENTAL_FPATAN_TINY(1'b1),.EXPERIMENTAL_FPATAN_PC64_GENERAL(1'b1),.EXPERIMENTAL_FPATAN_PC64_VECTORING(1'b1),
  .EXPERIMENTAL_FPATAN_NO_ROTATION(1'b1),.EXPERIMENTAL_FPATAN_ZERO_Y(1'b1),.EXPERIMENTAL_FPATAN_SIGNED(1'b1),
  .EXPERIMENTAL_FPATAN_RAW_SPECIAL(1'b1),.EXPERIMENTAL_FPATAN_SUB33(1'b1),.EXPERIMENTAL_FPATAN_PC64_GAP33(1'b1),
  .EXPERIMENTAL_FBSTP_FRACTIONAL(1'b1),.EXPERIMENTAL_ROUND_C1(1'b1)) coprocessor(
  .clk(clk),.step_enable(1'b1),.reset(reset_npx),.ckm(1'b0),
  .nps1_n(nps1_n),.nps2(1'b1),.cmd0(cmd[0]),.cmd1(cmd[1]),.nprd_n(nprd_n),.npwr_n(npwr_n),.peack_n(peack_n),
  .data_in(data_in),.data_out(data_out),.data_oe(data_oe),.pereq(pereq),.busy_n(npx_busy_n),.error_n(npx_error_n),
  .protected_mode(protected_mode),.protocol_fault(npx_protocol_fault),.memory_faulted(memory_faulted),.stack_top(stack_top),
  .tag_word(tag_word),.control_word(control_word),.status_word(status_word),
  .instruction_address(instruction_address),.operand_address(operand_address),.instruction_opcode(instruction_opcode),
  .pm_instruction_offset(pm_ip),.pm_instruction_selector(pm_cs),.pm_operand_offset(pm_offset),.pm_operand_selector(pm_selector));
 wire unused_npx=^{data_oe,protected_mode,memory_faulted,stack_top,tag_word,control_word,status_word,
  pm_ip,pm_cs,pm_offset,pm_selector,instruction_address,operand_address,instruction_opcode,cpu_ce};
 generate if(CE_RATIO<4)begin:ce_ratio_low
  initial $warning("pcs286_npx: CE_RATIO %0d is below 4: the 80287 misses the 80286 data channel window",CE_RATIO);
 end endgenerate
`ifdef __ICARUS__
 // Simulation check of the spacing of cpu_ce (clocks from one pulse to the next).
 integer ce_gap=0;reg ce_warned=0;
 always @(posedge clk)if(reset)ce_gap<=0;
  else if(cpu_ce)begin
   if(ce_gap!=0&&ce_gap<4&&!ce_warned)begin $display("WARNING: pcs286_npx: cpu_ce %0d clocks after the previous one, below 4: the 80287 misses the 80286 data channel window",ce_gap);ce_warned<=1;end
   ce_gap<=1;
  end else if(ce_gap!=0&&ce_gap<1000)ce_gap<=ce_gap+1;
`endif
endmodule
