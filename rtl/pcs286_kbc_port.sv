// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Board bus side of the M5L8042-243P (ports 60h and 64h): turns the
// request/response bus of the I/O path into the part's RD/WR/A0 strobes and
// applies the board's access policy. The policy is not the part: the part
// never refuses a host access.
// - Both profiles: a port other than 60h/64h answers error 1; a word access
//   or a debug write answers error 2. A debug read returns the byte without
//   clearing OBF.
// - GUEST_SAFE=0 (strict test profile) also refuses, with no effect on the
//   part, the accesses its data sheets tell the host not to make or that the
//   model does not cover: a write while IBF is set (error 3); a command the
//   model does not describe (error 2; 83h is accepted with KBC_83_COMPAT, as
//   the MiSTer composition does, and then has no effect); a pulse or D1h
//   while a pulse runs (2); a command that answers while a byte is in or on
//   its way to the output buffer (3); D1h data with bit 7 = 0 or during a
//   pulse (2); a data byte with no parameter pending when no keyboard is
//   connected (2); and, unless INDEPENDENT_INPUT, a keyboard byte while an
//   answer is on its way to the output buffer (3). D2h/D3h data counts as
//   a command that answers.
// - AUX_ENABLE=0: nothing is connected to the auxiliary port (the part's
//   byte for it is never taken; no byte comes from it).
// - GUEST_SAFE=1 (production) refuses nothing more.
module pcs286_kbc_port #(
 parameter INPUT_CYCLES=2,OUTPUT_CYCLES=3,SELF_TEST_CYCLES=5,PULSE_CYCLES=6,
 parameter KEYBOARD_ENABLE=0,KBC_83_COMPAT=0,INDEPENDENT_INPUT=0,GUEST_SAFE=0,AUX_ENABLE=0,
 parameter [7:0] INPUT_PORT=8'h80
)(
 input wire clk,reset,service_tick,req_valid,output wire req_ready,
 input wire req_write,req_word,req_debug,input wire [15:0] req_port,req_wdata,
 output reg rsp_valid=0,input wire rsp_ready,output reg [15:0] rsp_rdata=0,
 output reg [1:0] rsp_error=0,
 output wire a20,reset_level,irq1,irq12,keyboard_inhibited,aux_inhibited,
 output wire [7:0] status_byte,command_byte,output_port,vendor_p2,
 input wire keyboard_rx_valid,input wire [7:0] keyboard_rx_data,output wire keyboard_rx_ready,
 output wire keyboard_tx_valid,output wire [7:0] keyboard_tx_data,input wire keyboard_tx_ready,
 input wire aux_rx_valid,input wire [7:0] aux_rx_data,output wire aux_rx_ready,
 output wire aux_tx_valid,output wire [7:0] aux_tx_data,input wire aux_tx_ready
);
 wire ibf,obf,output_pending,pulse_active,rx_ready,tx_valid,a_rx_ready,a_tx_valid;
 wire [7:0] parameter_command,dout;
 wire accept=req_valid&&req_ready;
 wire data_port=req_port==16'h60,command_port=req_port==16'h64;
 wire [7:0] c=req_wdata[7:0];
 function automatic described(input [7:0] v);
  described=(v>=8'h20&&v<=8'h7f)||v==8'h80||v==8'h84||(v>=8'ha4&&v<=8'ha9)||v==8'haa||v==8'hab||
   v==8'had||v==8'hae||v==8'hc0||v==8'hcf||(v>=8'hd0&&v<=8'hd4)||v==8'he0||v>=8'hf0||
   (KBC_83_COMPAT&&v==8'h83);
 endfunction
 function automatic answers(input [7:0] v);
  answers=(v>=8'h20&&v<=8'h3f)||v==8'h80||v==8'ha4||v==8'ha9||v==8'haa||v==8'hab||v==8'hc0||v==8'hd0||v==8'he0;
 endfunction
 wire parameter_pending=parameter_command!=0;
 reg [1:0] refusal;
 always @* begin
  refusal=0;
  if(!data_port&&!command_port)refusal=1;
  else if(req_word||(req_debug&&req_write))refusal=2;
  else if(req_write&&!GUEST_SAFE)begin
   if(ibf)refusal=3;
   else if(command_port&&(!described(c)||(pulse_active&&(c>=8'hf0||c==8'hd1))))refusal=2;
   else if(command_port&&answers(c)&&(obf||output_pending))refusal=3;
   else if(data_port&&parameter_command==8'hd1&&(!c[7]||pulse_active))refusal=2;
   else if(data_port&&(parameter_command==8'hd2||parameter_command==8'hd3)&&(obf||output_pending))refusal=3;
   else if(data_port&&!parameter_pending&&!KEYBOARD_ENABLE)refusal=2;
   else if(data_port&&!parameter_pending&&output_pending&&!INDEPENDENT_INPUT)refusal=3;
  end
 end
 wire strobe=accept&&refusal==0;
 // Bus requests are taken between service ticks.
 assign req_ready=!reset&&!service_tick&&(!rsp_valid||rsp_ready);
 pcs286_m5l8042_243p #(.INPUT_CYCLES(INPUT_CYCLES),.OUTPUT_CYCLES(OUTPUT_CYCLES),.SELF_TEST_CYCLES(SELF_TEST_CYCLES),
  .PULSE_CYCLES(PULSE_CYCLES),.INPUT_PORT(INPUT_PORT)) part(.clk(clk),.reset(reset),.tick(service_tick),
  .wr(strobe&&req_write),.rd(strobe&&!req_write&&!req_debug),.a0(command_port),.din(c),.dout(dout),
  .a20(a20),.reset_level(reset_level),.irq1(irq1),.irq12(irq12),.status(status_byte),.command_byte(command_byte),
  .output_port(output_port),.p2(vendor_p2),.kbd_inhibit(keyboard_inhibited),
  .kbd_rx_valid(KEYBOARD_ENABLE&&keyboard_rx_valid),.kbd_rx_data(keyboard_rx_data),.kbd_rx_ready(rx_ready),
  .kbd_tx_valid(tx_valid),.kbd_tx_data(keyboard_tx_data),.kbd_tx_ready(KEYBOARD_ENABLE&&keyboard_tx_ready),
  .aux_inhibit(aux_inhibited),.aux_rx_valid(AUX_ENABLE&&aux_rx_valid),.aux_rx_data(aux_rx_data),.aux_rx_ready(a_rx_ready),
  .aux_tx_valid(a_tx_valid),.aux_tx_data(aux_tx_data),.aux_tx_ready(AUX_ENABLE&&aux_tx_ready),
  .ibf(ibf),.obf(obf),.output_pending(output_pending),.pulse_active(pulse_active),
  .parameter_command(parameter_command));
 assign keyboard_rx_ready=KEYBOARD_ENABLE&&rx_ready;
 assign keyboard_tx_valid=KEYBOARD_ENABLE&&tx_valid;
 assign aux_rx_ready=AUX_ENABLE&&a_rx_ready;
 assign aux_tx_valid=AUX_ENABLE&&a_tx_valid;
 always @(posedge clk)begin
  if(reset)begin rsp_valid<=0;rsp_rdata<=0;rsp_error<=0;end
  else begin
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   if(accept)begin
    rsp_valid<=1;rsp_error<=refusal;
    rsp_rdata<=(!req_write&&refusal==0)?{8'b0,dout}:16'h0;
   end
  end
 end
endmodule
