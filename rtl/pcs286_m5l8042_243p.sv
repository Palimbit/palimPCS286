// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Mitsubishi M5L8042-243P, the PCS 286 keyboard controller: a UPI-42 with a
// 2 KiB mask ROM of Olivetti programming 243. The ROM has not been read, so
// this module describes what the part presents to the board, from:
//  [U] Intel UPI-41AH/42AH data sheet 210393, pp. 4-70, 4-71 (data bus
//      buffers, status, F1 from A0, flags change after the RD/WR edge);
//  [M] Intel UPI-41A User's Manual, April 1980, p. 2-12 (RESET sets ports 1
//      and 2 to input mode and clears F0 and F1);
//  [A] IBM 5170 Technical Reference 6280070 (1985), pp. 1-42..1-55 (AT
//      keyboard controller: initialization, translation, status, commands,
//      ports);
//  [P] IBM Personal System/2 Hardware Interface Technical Reference (May
//      1988), "Keyboard and Auxiliary Device Controller (Type 1)", pp. 1-15
//      (auxiliary device channel, IRQ12, commands A7h-A9h, D2h-D4h);
//  [B] how Olivetti PCS 286 BIOS 1.42 uses the part (F000:xxxx). No
//      document describes these behaviours.
//
// Host interface [U]. A host write latches DBBIN, sets IBF and copies A0 to
// F1. A host read with A0=0 returns DBBOUT and clears OBF; with A0=1 it
// returns the status register. wr and rd are one-clock strobes.
// Status [A p.1-49]: 7 parity error, 6 receive time-out, 5 transmit time-out,
// 4 inhibit switch (P1 bit 7, sampled when a byte enters DBBOUT), 3 F1, 2 F0
// (system flag), 1 IBF, 0 OBF. Bit 5 is also set while the byte in DBBOUT
// came from the auxiliary device; it is valid only with OBF [P p.4, p.11].
// Bits 7-4 read 1 after RESET until the first byte enters DBBOUT [B]: with
// the system flag 0, BIOS 1.42 polls the status port for F0h (F000:8007,
// F000:80B7) before it sends any command. F0 is 0 after RESET [M],
// [A p.1-42].
//
// Firmware timing is not known. The controller takes a byte from DBBIN
// INPUT_CYCLES ticks after the host wrote it (SELF_TEST_CYCLES more for AAh)
// and a byte it produces enters DBBOUT OUTPUT_CYCLES ticks later; a tick is
// the board service tick (1 us). It takes no byte from DBBIN while a byte is
// on its way to DBBOUT or while it sends to a device and waits for the
// answer.
//
// Commands written to port 64h [A pp.1-51..1-54]:
//  20h command byte to DBBOUT. 60h next data byte to the command byte, bit 2
//  also to the system flag. AAh self test: 55h; keyboard interface enabled
//  (command byte bit 4 cleared), inhibit override (bit 3) and system flag set
//  [A p.1-42]. ABh interface test: 00h. ADh/AEh set/clear command byte bit 4.
//  C0h input port P1 (INPUT_PORT), with bit 1 the auxiliary data line [P p.5],
//  high: the line is idle when the byte-level model reads it. D0h output
//  port. D1h next data byte to the output port. E0h test inputs: T0 keyboard
//  clock in bit 0, T1 keyboard data in bit 1. F0h-FFh pulse low, for
//  PULSE_CYCLES ticks (about 6 us), the output port bits 0-3 whose command
//  bit is 0.
//  [B] 21h-3Fh / 61h-7Fh read / write controller RAM byte (command & 1Fh);
//  byte 0 is the command byte. The BIOS reads 2Dh and writes 6Dh
//  (F000:4952, F000:495B).
//  [B] CFh no effect; the BIOS sends it before 80h and 84h (F000:F23D).
//  [B] 80h P2 to DBBOUT; 84h next data byte to P2. P2 bits 7, 2 and 4 are
//  RSEL2..0 of the HT101A (F000:02E3, mask 94h; read back and compared at
//  F000:0323, F000:0346). The BIOS clears P2 bits 0 and 1 with 84h and goes
//  on (F000:433B): they are not the reset and A20 lines.
//  [B] D1h sets A20 (bit 1) and reset (bit 0) and leaves P2: the BIOS
//  switches A20 with D1h CDh/CFh (F000:E366) and keeps its memory map, and
//  with bit 4 = 0 the keyboard interrupt keeps working. Bits 6 and 7 are the
//  keyboard clock and data outputs [A p.1-55]; bits 2 and 3 the auxiliary
//  data and clock outputs [P p.6]; bits 4 and 5 are only kept.
//  [B] A4h F1h to DBBOUT. A5h takes data bytes up to and including 00h.
//  A6h no effect. The BIOS sends A4h, A6h (F000:5684), A5h (F000:4F72), A8h,
//  A7h (F000:5630) and D4h (F000:8E84).
//  [P pp.7-10] Auxiliary device: command byte bit 5 disables its interface,
//  bit 1 enables IRQ12. A7h sets bit 5, A8h clears it. A9h interface test:
//  00h (no error) to DBBOUT, a controller answer (IRQ1 path). D2h: the next
//  data byte enters DBBOUT as if from the keyboard; D3h: as if from the
//  auxiliary device. D4h: the next data byte is sent to the auxiliary
//  device. D0h answers output port bit 5 IRQ12 (auxiliary byte in DBBOUT),
//  bit 4 IRQ1 (other byte in DBBOUT), bit 3 auxiliary clock out, bit 2
//  auxiliary data out [P p.6].
//  [B] Command byte bit 5 does not stop the translation: the BIOS writes 74h
//  and 75h (F000:42D3, F000:49EF) and then reads Set 1 codes (F000:CB36).
//  Any other command (C1h and C2h among them) is taken with no effect.
// After RESET [M]: P2 and the output port high (A20 enabled, reset line
// released), P1 an input.
//
// Keyboard line, byte by byte. The controller holds the keyboard clock low
// (kbd_inhibit) while command byte bit 4 is set, while output port bit 6 is
// 0, while a byte is in DBBOUT or on its way there, while the host has a
// byte in DBBIN and while the auxiliary line is busy; while it waits for the
// answer to a byte it sent it holds it only for DBBOUT [A p.1-43, p.1-48]. A
// data byte written to 60h with no parameter pending goes to the keyboard
// [A p.1-51] and clears command byte bit 4 ([B]: the BIOS sends FFh after
// ADh and waits for FAh/AAh, F000:D1B6). If the keyboard does not take it
// within SEND_TICKS (15 ms) the controller produces FEh with transmit
// time-out; if no answer comes within RESPONSE_TICKS (25 ms), FEh with
// transmit and receive time-out [A p.1-48]. A received byte that is not such
// an answer is a scan code; scan codes are dropped while P1 bit 7 is 0 and
// command byte bit 3 is 0 [A p.1-48]. With command byte bit 6 set each byte
// is translated (pcs286_set2_to_set1) and F0h xx becomes translated xx with
// bit 7 set [A pp.1-45..1-47, p.1-51]. IRQ1 is OBF while command byte bit 0
// is set [A p.1-52] and the byte is not from the auxiliary device [P p.8].
//
// Auxiliary line, byte by byte [P pp.7-13]. The controller holds the
// auxiliary clock low (aux_inhibit) while command byte bit 5 is set, while
// output port bit 3 is 0, while a byte is in DBBOUT or on its way there,
// while the host has a byte in DBBIN and while the keyboard line is busy;
// while it waits for the answer to a byte it sent it holds it only for
// DBBOUT, bit 5 and bit 3. A byte goes to the device only while bit 5 is 0
// and bit 3 is 1. The data byte of D4h clears bit 5, as a data byte for the
// keyboard clears bit 4 (`unknown`, [P] is silent; [B]: the BIOS writes
// command byte 65h, then D4h FFh, and polls for FAh, AAh and the ID,
// F000:8CF8-8D2B, also from POST at F000:5647). A byte from the device is never translated or dropped: it
// enters DBBOUT with status bit 5 set, and IRQ12 is high while it is there
// and command byte bit 1 is set [P p.6, p.8]; reading 60h clears OBF and
// with it IRQ12 [P p.6]. When both devices offer a byte in the same clock the
// keyboard byte is taken and the auxiliary device keeps its byte. A byte for
// the device that is not taken within SEND_TICKS, or not answered within
// RESPONSE_TICKS, gives FEh with status bits 6 (general time-out, [P p.3])
// and 5 (auxiliary byte); the delays and the FEh are `unknown`: [P] names
// the error only.
module pcs286_m5l8042_243p #(
 parameter INPUT_CYCLES=2,OUTPUT_CYCLES=3,SELF_TEST_CYCLES=5,PULSE_CYCLES=6,
 parameter SEND_TICKS=15000,RESPONSE_TICKS=25000,
 parameter [7:0] INPUT_PORT=8'h80
)(
 input wire clk,reset,tick,
 input wire wr,rd,a0,input wire [7:0] din,output wire [7:0] dout,
 output wire a20,reset_level,irq1,irq12,
 output wire [7:0] status,output reg [7:0] command_byte=8'h10,
 output reg [7:0] output_port=8'hff,p2=8'hff,
 output wire kbd_inhibit,
 input wire kbd_rx_valid,input wire [7:0] kbd_rx_data,output wire kbd_rx_ready,
 output wire kbd_tx_valid,output wire [7:0] kbd_tx_data,input wire kbd_tx_ready,
 output wire aux_inhibit,
 input wire aux_rx_valid,input wire [7:0] aux_rx_data,output wire aux_rx_ready,
 output wire aux_tx_valid,output wire [7:0] aux_tx_data,input wire aux_tx_ready,
 // State seen by the board's host-bus policy; no effect on the part.
 output wire ibf,obf,output_pending,pulse_active,
 output reg [7:0] parameter_command=0
);
 reg [7:0] ram[1:31];
 reg [7:0] dbbin=0,dbbout=0,pending=0,sent=0,aux_sent=0;
 reg [3:0] pulse_mask=0;
 reg ibf_r=0,obf_r=0,f1=0,f0=0,break_prefix=0,power_on_status=1,inhibit_switch=0;
 reg aobf=0,pending_aux=0;
 reg [2:0] errors=0,next_errors=0;
 reg [15:0] input_remaining=0,output_remaining=0,pulse_remaining=0,line_timer=0,aux_timer=0;
 localparam IDLE=2'd0,SEND=2'd1,ANSWER=2'd2;
 reg [1:0] line=IDLE,aux_line=IDLE;
 wire [7:0] translated;
 pcs286_set2_to_set1 translation(.scan_in(kbd_rx_data),.scan_out(translated));
 assign ibf=ibf_r;assign obf=obf_r;
 assign output_pending=output_remaining!=0;
 assign pulse_active=pulse_remaining!=0;
 assign status=power_on_status?{4'hf,f1,f0,ibf_r,obf_r}:{errors[2:1],errors[0]||aobf,inhibit_switch,f1,f0,ibf_r,obf_r};
 assign dout=a0?status:dbbout;
 wire [7:0] port_lines=output_port&~{4'b0,pulse_mask};
 assign a20=port_lines[1];assign reset_level=!port_lines[0];
 assign irq1=command_byte[0]&&obf_r&&!aobf;
 assign irq12=command_byte[1]&&obf_r&&aobf;
 wire clock_low=obf_r||output_pending||!port_lines[6];
 assign kbd_inhibit=line==ANSWER?clock_low:(clock_low||command_byte[4]||ibf_r||line==SEND||aux_line!=IDLE);
 assign kbd_rx_ready=!reset&&!kbd_inhibit;
 assign kbd_tx_valid=!reset&&line==SEND;assign kbd_tx_data=sent;
 wire aux_clock_low=obf_r||output_pending||!port_lines[3]||command_byte[5];
 assign aux_inhibit=aux_line==ANSWER?aux_clock_low:(aux_clock_low||ibf_r||aux_line==SEND||line!=IDLE);
 assign aux_rx_ready=!reset&&!aux_inhibit&&!(kbd_rx_valid&&kbd_rx_ready);
 assign aux_tx_valid=!reset&&aux_line==SEND&&!command_byte[5]&&port_lines[3];assign aux_tx_data=aux_sent;
 wire take=tick&&ibf_r&&!output_pending&&line==IDLE&&aux_line==IDLE&&input_remaining<=1;
 wire scan_dropped=line!=ANSWER&&!INPUT_PORT[7]&&!command_byte[3];
 initial if(INPUT_CYCLES<1||OUTPUT_CYCLES<1||SELF_TEST_CYCLES<0||PULSE_CYCLES<1||
  INPUT_CYCLES+SELF_TEST_CYCLES>65535||OUTPUT_CYCLES>65535||PULSE_CYCLES>65535||
  SEND_TICKS<1||RESPONSE_TICKS<1||SEND_TICKS>65535||RESPONSE_TICKS>65535)
  $fatal(1,"unsupported M5L8042 timing");
 integer i;
 task produce(input [7:0] value,input [2:0] flags);
  begin pending<=value;next_errors<=flags;pending_aux<=0;output_remaining<=OUTPUT_CYCLES;end
 endtask
 task produce_aux(input [7:0] value,input [2:0] flags);
  begin pending<=value;next_errors<=flags;pending_aux<=1;output_remaining<=OUTPUT_CYCLES;end
 endtask
 always @(posedge clk)begin
  if(reset)begin
   command_byte<=8'h10;output_port<=8'hff;p2<=8'hff;parameter_command<=0;
   dbbin<=0;dbbout<=0;pending<=0;sent<=0;aux_sent<=0;pulse_mask<=0;
   ibf_r<=0;obf_r<=0;f1<=0;f0<=0;break_prefix<=0;power_on_status<=1;inhibit_switch<=0;
   aobf<=0;pending_aux<=0;
   errors<=0;next_errors<=0;input_remaining<=0;output_remaining<=0;pulse_remaining<=0;
   line_timer<=0;line<=IDLE;aux_timer<=0;aux_line<=IDLE;
   for(i=1;i<32;i=i+1)ram[i]<=0;
  end else begin
   if(rd&&!a0)obf_r<=0;
   if(tick)begin
    if(pulse_remaining!=0)begin
     pulse_remaining<=pulse_remaining-1'b1;
     if(pulse_remaining==1)pulse_mask<=0;
    end
    if(input_remaining>1)input_remaining<=input_remaining-1'b1;
    if(output_remaining!=0)begin
     output_remaining<=output_remaining-1'b1;
     if(output_remaining==1)begin
      dbbout<=pending;obf_r<=1;aobf<=pending_aux;power_on_status<=0;errors<=next_errors;inhibit_switch<=INPUT_PORT[7];
     end
    end
    if(line==SEND&&!kbd_tx_ready)begin
     if(line_timer<=1)begin line<=IDLE;produce(8'hfe,3'b001);end
     else line_timer<=line_timer-1'b1;
    end else if(line==ANSWER&&!(kbd_rx_valid&&kbd_rx_ready))begin
     if(line_timer<=1)begin line<=IDLE;produce(8'hfe,3'b011);end
     else line_timer<=line_timer-1'b1;
    end
    if(aux_line==SEND&&!(aux_tx_valid&&aux_tx_ready))begin
     if(aux_timer<=1)begin aux_line<=IDLE;produce_aux(8'hfe,3'b010);end
     else aux_timer<=aux_timer-1'b1;
    end else if(aux_line==ANSWER&&!(aux_rx_valid&&aux_rx_ready))begin
     if(aux_timer<=1)begin aux_line<=IDLE;produce_aux(8'hfe,3'b010);end
     else aux_timer<=aux_timer-1'b1;
    end
   end
   if(line==SEND&&kbd_tx_ready)begin line<=ANSWER;line_timer<=RESPONSE_TICKS;end
   if(aux_line==SEND&&aux_tx_valid&&aux_tx_ready)begin aux_line<=ANSWER;aux_timer<=RESPONSE_TICKS;end
   if(take)begin
    ibf_r<=0;input_remaining<=0;
    if(f1)begin
     parameter_command<=0;
     if(dbbin==8'h20)produce(command_byte,3'b0);
     else if(dbbin>8'h20&&dbbin<=8'h3f)produce(ram[dbbin[4:0]],3'b0);
     else if(dbbin>=8'h60&&dbbin<=8'h7f)parameter_command<=dbbin;
     else if(dbbin>=8'hf0)begin
      if(dbbin[3:0]!=4'hf)begin pulse_mask<=~dbbin[3:0];pulse_remaining<=PULSE_CYCLES;end
     end else case(dbbin)
      8'h80:produce(p2,3'b0);
      8'h84,8'hd1,8'hd2,8'hd3,8'hd4,8'ha5:parameter_command<=dbbin;
      8'ha4:produce(8'hf1,3'b0);
      8'ha7:command_byte<=command_byte|8'h20;
      8'ha8:command_byte<=command_byte&8'hdf;
      8'ha9:produce(8'h00,3'b0);
      8'haa:begin command_byte<=(command_byte|8'h0c)&8'hef;f0<=1;break_prefix<=0;produce(8'h55,3'b0);end
      8'hab:produce(8'h00,3'b0);
      8'had:command_byte<=command_byte|8'h10;
      8'hae:command_byte<=command_byte&8'hef;
      8'hc0:produce(INPUT_PORT|8'h02,3'b0);
      // Keyboard data and clock outputs [A p.1-55], IRQ12 and IRQ1, auxiliary
      // clock and data outputs [P p.6], output port bits 1-0.
      8'hd0:produce({port_lines[7],port_lines[6]&&!command_byte[4],obf_r&&aobf,obf_r&&!aobf,
                     port_lines[3]&&!command_byte[5],port_lines[2:0]},3'b0);
      8'he0:produce({6'b0,port_lines[7],port_lines[6]&&!command_byte[4]},3'b0);
      default:;
     endcase
    end else begin
     if(parameter_command==8'h60)begin command_byte<=dbbin;f0<=dbbin[2];parameter_command<=0;end
     else if(parameter_command>8'h60&&parameter_command<=8'h7f)begin ram[parameter_command[4:0]]<=dbbin;parameter_command<=0;end
     else if(parameter_command==8'hd1)begin output_port<=dbbin;parameter_command<=0;end
     else if(parameter_command==8'h84)begin p2<=dbbin;parameter_command<=0;end
     else if(parameter_command==8'hd2)begin produce(dbbin,3'b0);parameter_command<=0;end
     else if(parameter_command==8'hd3)begin produce_aux(dbbin,3'b0);parameter_command<=0;end
     else if(parameter_command==8'hd4)begin command_byte<=command_byte&8'hdf;aux_sent<=dbbin;aux_line<=SEND;aux_timer<=SEND_TICKS;parameter_command<=0;end
     else if(parameter_command==8'ha5)begin if(dbbin==8'h00)parameter_command<=0;end
     else begin command_byte<=command_byte&8'hef;sent<=dbbin;line<=SEND;line_timer<=SEND_TICKS;end
    end
   end
   if(kbd_rx_valid&&kbd_rx_ready)begin
    if(line==ANSWER)line<=IDLE;
    if(!scan_dropped)begin
     if(command_byte[6]&&kbd_rx_data==8'hf0)break_prefix<=1;
     else begin
      produce(command_byte[6]?translated|{break_prefix,7'b0}:kbd_rx_data,3'b0);
      break_prefix<=0;
     end
    end
   end
   if(aux_rx_valid&&aux_rx_ready)begin
    if(aux_line==ANSWER)aux_line<=IDLE;
    produce_aux(aux_rx_data,3'b0);
   end
   if(wr)begin
    dbbin<=din;ibf_r<=1;f1<=a0;
    input_remaining<=INPUT_CYCLES+((a0&&din==8'haa)?SELF_TEST_CYCLES:0);
   end
  end
 end
endmodule
