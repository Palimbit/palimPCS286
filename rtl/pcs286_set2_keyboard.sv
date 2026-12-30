// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Keyboard on the PCS 286 keyboard connector: an IBM-type 101/102-key
// keyboard in scan code sets 2, 1 and 3, from the IBM 5170 Technical
// Reference 6183355 (1986), pp. 4-36..4-63. The line is modelled byte by
// byte: a byte goes to the controller only while the controller does not hold
// the clock low (inhibited); commands from the controller arrive as bytes.
// Key events come from the board's host keyboard as set 2 bytes (make codes,
// E0h and F0h prefixes), one make per key press and one break per release.
// - Scan code set 1 (F0h 01h, p. 4-42): each byte goes out as the set 1 code
//   of the key, base codes as in the tables of pp. 4-49..4-53: the system
//   scan codes of the translation table (6280070 pp. 1-45..1-47), a break as
//   the make code with bit 7 set instead of F0h, E0h and E1h unchanged.
// - Scan code set 3 (F0h 03h, pp. 4-58..4-60): one code per key, no E0h
//   prefix and no extra shift codes; the break is F0h and the make code.
//   Each key has a type: typematic, make/break, make only or
//   typematic/make/break. A make is always sent; the break only for the
//   make/break types; only a typematic type repeats. The four types are named
//   by the commands F7h-FDh (p. 4-43); a "Typematic" key sends no break, as
//   the separate "Typematic/Make/Break" type implies. The default types are
//   the table's column; F5h, F6h and the BAT restore them, F7h-FAh set all
//   keys, FBh-FDh the keys identified by their set 3 codes after the command
//   (other values are acknowledged and change nothing). Pause (key 126) is
//   sent as its code 62h when it is pressed and, for a break type, F0h 62h
//   at the end of its set 2 sequence. Key types act on set 3 only.
// - Typematic (pp. 4-38, 4-45..4-46): the last key pressed, except Pause
//   (and in set 3 a key whose type does not repeat), repeats its make code
//   after the delay, (1 + bits 6-5) x 250 ms, every
//   period, (8 + bits 2-0) x 2^(bits 4-3) x 4.17 ms; 2Bh after power-on, F5h
//   and F6h (500 ms, 10.9 per second). Repeating stops when that key is
//   released, also with other keys still held; F0h, F5h, F6h, FFh and the BAT
//   clear the typematic key. While the interface is inhibited no repeat is
//   stored (p. 4-38). tick is 1 us.
// - Buffer: 16 bytes; when it is full an overrun code (00h, FFh in set 1)
//   takes the 17th place and further bytes are lost (p. 4-37). Answers to
//   commands do not take buffer places and go before scan codes.
//   HOLD_WHEN_FULL=1: a full buffer holds the next key event instead (board
//   option for a host key source that must not lose keys).
// - Power-on: the basic assurance test ends POR_TICKS+BAT_TICKS after reset
//   (POR 150 ms to 2 s, BAT 300 to 500 ms), then AAh; LEDs on during the BAT;
//   commands and key events are ignored until then (p. 4-39). LEDs are off
//   after power-on (p. 4-44). POR_TICKS=0 is a keyboard that was powered
//   before the reset: no test, scanning at once.
// - Commands (pp. 4-40..4-46): EDh LEDs (option bits 2-0), EEh echo, F0h
//   select set (00h reports the set), F2h ACK, ABh, 83h, F3h typematic
//   rate/delay, F4h enable, F5h default disable, F6h set default, F7h-FAh all
//   keys type, FBh-FDh key type (then key identifications), FEh resend (the
//   last byte other than a resend), FFh reset (ACK; BAT_TICKS after the
//   controller has taken the ACK, AAh). EFh, F1h and other bytes that are not
//   an expected option are answered FEh. A command received instead of an
//   option byte ends the waiting command, and any new command drops the
//   answers not yet sent (p. 4-47). While an option byte or the ID is
//   pending no scan code is sent.
//   F5h/F4h/F6h/F0h/F7h-FDh clear the buffer. A disabled keyboard (F5h, or
//   before the BAT ends) drops key events; while an option byte or the ID is
//   pending it holds them.
// - KEYBOARD_102: the key layout behind set 2 code 5Dh for set 3: 0 the
//   101-key keyboard (key 29, set 3 5Ch), 1 the 102-key one (key 42, 53h).
//   Which one the PCS 286 shipped with is not documented here.
// Not modelled: parity, line contention.
module pcs286_set2_keyboard #(parameter POR_TICKS=150000,BAT_TICKS=300000,HOLD_WHEN_FULL=0,KEYBOARD_102=0)(
 input wire clk,reset,tick,inhibited,
 input wire command_valid,output wire command_ready,input wire [7:0] command_data,
 input wire event_valid,output wire event_ready,input wire [7:0] event_data,
 output wire data_valid,input wire data_ready,output wire [7:0] data,
 output reg scanning=POR_TICKS==0,output reg [2:0] leds=0
);
 reg [7:0] fifo[0:15];reg [3:0] head=0,tail=0;reg [4:0] count=0;reg overrun=0;
 reg [23:0] replies=0;reg [1:0] reply_count=0;
 reg [7:0] option_for=0,last_byte=8'hfe,typematic=8'h2b;reg [1:0] code_set=2;
 reg resend_pending=0,reset_ack_pending=0,identifying=0;
 reg typ_active=0,typ_e0=0;reg [7:0] typ_code=0;reg [19:0] typ_timer=0;reg repeat_tail=0;
 localparam [20:0] POWER_ON=POR_TICKS==0?21'd0:POR_TICKS+BAT_TICKS;
 reg [20:0] bat=POWER_ON;
 wire in_bat=bat!=0;
 wire answer_selected=resend_pending||reply_count!=0;
 wire scan_out=scanning&&option_for==0&&!identifying&&!reset_ack_pending&&!in_bat;
 wire [7:0] overrun_code=code_set==1?8'hff:8'h00;
 assign data_valid=!reset&&!inhibited&&(answer_selected||(scan_out&&(count!=0||overrun)));
 assign data=resend_pending?last_byte:reply_count!=0?replies[7:0]:count!=0?fifo[head]:overrun_code;
 assign command_ready=!reset&&!in_bat;
 wire holding=scanning&&!in_bat&&!reset_ack_pending&&(option_for!=0||identifying);
 // pend: the code after F0h of a set 3 break, one clock after the F0h.
 reg pend=0;reg [7:0] pend_code=0;
 assign event_ready=!reset&&!holding&&!repeat_tail&&!pend&&!(HOLD_WHEN_FULL&&scan_out&&count==16);
 initial if(POR_TICKS+BAT_TICKS>2097151||BAT_TICKS<1)$fatal(1,"unsupported keyboard timing");

 // ---- Set 3 tables (pp.4-54..4-60). set3_code: the set 3 code of the key
 // whose set 2 make code is {E0h prefix, code}, bit 8 set for a key. Set 2
 // 5Dh is key 29 of the 101-key keyboard or key 42 of the 102-key one
 // (KEYBOARD_102). E0h 12h and E0h 59h are the extra shift codes of set 2,
 // no key. 84h is key 124 with Alt and E0h 7Eh key 126 with Ctrl (p.4-57).
 function automatic [8:0] set3_code(input [8:0] code);
  case(code)
   9'h001:set3_code={1'b1,8'h47};
   9'h003:set3_code={1'b1,8'h27};
   9'h004:set3_code={1'b1,8'h17};
   9'h005:set3_code={1'b1,8'h07};
   9'h006:set3_code={1'b1,8'h0f};
   9'h007:set3_code={1'b1,8'h5e};
   9'h009:set3_code={1'b1,8'h4f};
   9'h00a:set3_code={1'b1,8'h3f};
   9'h00b:set3_code={1'b1,8'h2f};
   9'h00c:set3_code={1'b1,8'h1f};
   9'h00d:set3_code={1'b1,8'h0d};
   9'h00e:set3_code={1'b1,8'h0e};
   9'h011:set3_code={1'b1,8'h19};
   9'h012:set3_code={1'b1,8'h12};
   9'h014:set3_code={1'b1,8'h11};
   9'h015:set3_code={1'b1,8'h15};
   9'h016:set3_code={1'b1,8'h16};
   9'h01a:set3_code={1'b1,8'h1a};
   9'h01b:set3_code={1'b1,8'h1b};
   9'h01c:set3_code={1'b1,8'h1c};
   9'h01d:set3_code={1'b1,8'h1d};
   9'h01e:set3_code={1'b1,8'h1e};
   9'h021:set3_code={1'b1,8'h21};
   9'h022:set3_code={1'b1,8'h22};
   9'h023:set3_code={1'b1,8'h23};
   9'h024:set3_code={1'b1,8'h24};
   9'h025:set3_code={1'b1,8'h25};
   9'h026:set3_code={1'b1,8'h26};
   9'h029:set3_code={1'b1,8'h29};
   9'h02a:set3_code={1'b1,8'h2a};
   9'h02b:set3_code={1'b1,8'h2b};
   9'h02c:set3_code={1'b1,8'h2c};
   9'h02d:set3_code={1'b1,8'h2d};
   9'h02e:set3_code={1'b1,8'h2e};
   9'h031:set3_code={1'b1,8'h31};
   9'h032:set3_code={1'b1,8'h32};
   9'h033:set3_code={1'b1,8'h33};
   9'h034:set3_code={1'b1,8'h34};
   9'h035:set3_code={1'b1,8'h35};
   9'h036:set3_code={1'b1,8'h36};
   9'h03a:set3_code={1'b1,8'h3a};
   9'h03b:set3_code={1'b1,8'h3b};
   9'h03c:set3_code={1'b1,8'h3c};
   9'h03d:set3_code={1'b1,8'h3d};
   9'h03e:set3_code={1'b1,8'h3e};
   9'h041:set3_code={1'b1,8'h41};
   9'h042:set3_code={1'b1,8'h42};
   9'h043:set3_code={1'b1,8'h43};
   9'h044:set3_code={1'b1,8'h44};
   9'h045:set3_code={1'b1,8'h45};
   9'h046:set3_code={1'b1,8'h46};
   9'h049:set3_code={1'b1,8'h49};
   9'h04a:set3_code={1'b1,8'h4a};
   9'h04b:set3_code={1'b1,8'h4b};
   9'h04c:set3_code={1'b1,8'h4c};
   9'h04d:set3_code={1'b1,8'h4d};
   9'h04e:set3_code={1'b1,8'h4e};
   9'h052:set3_code={1'b1,8'h52};
   9'h054:set3_code={1'b1,8'h54};
   9'h055:set3_code={1'b1,8'h55};
   9'h058:set3_code={1'b1,8'h14};
   9'h059:set3_code={1'b1,8'h59};
   9'h05a:set3_code={1'b1,8'h5a};
   9'h05b:set3_code={1'b1,8'h5b};
   9'h061:set3_code={1'b1,8'h13};
   9'h066:set3_code={1'b1,8'h66};
   9'h069:set3_code={1'b1,8'h69};
   9'h06b:set3_code={1'b1,8'h6b};
   9'h06c:set3_code={1'b1,8'h6c};
   9'h070:set3_code={1'b1,8'h70};
   9'h071:set3_code={1'b1,8'h71};
   9'h072:set3_code={1'b1,8'h72};
   9'h073:set3_code={1'b1,8'h73};
   9'h074:set3_code={1'b1,8'h74};
   9'h075:set3_code={1'b1,8'h75};
   9'h076:set3_code={1'b1,8'h08};
   9'h077:set3_code={1'b1,8'h76};
   9'h078:set3_code={1'b1,8'h56};
   9'h079:set3_code={1'b1,8'h7c};
   9'h07a:set3_code={1'b1,8'h7a};
   9'h07b:set3_code={1'b1,8'h84};
   9'h07c:set3_code={1'b1,8'h7e};
   9'h07d:set3_code={1'b1,8'h7d};
   9'h07e:set3_code={1'b1,8'h5f};
   9'h083:set3_code={1'b1,8'h37};
   9'h084:set3_code={1'b1,8'h57};
   9'h111:set3_code={1'b1,8'h39};
   9'h114:set3_code={1'b1,8'h58};
   9'h14a:set3_code={1'b1,8'h77};
   9'h15a:set3_code={1'b1,8'h79};
   9'h169:set3_code={1'b1,8'h65};
   9'h16b:set3_code={1'b1,8'h61};
   9'h16c:set3_code={1'b1,8'h6e};
   9'h170:set3_code={1'b1,8'h67};
   9'h171:set3_code={1'b1,8'h64};
   9'h172:set3_code={1'b1,8'h60};
   9'h174:set3_code={1'b1,8'h6a};
   9'h175:set3_code={1'b1,8'h63};
   9'h17a:set3_code={1'b1,8'h6d};
   9'h17c:set3_code={1'b1,8'h57};
   9'h17d:set3_code={1'b1,8'h6f};
   9'h17e:set3_code={1'b1,8'h62};
   9'h05d:set3_code={1'b1,KEYBOARD_102?8'h53:8'h5c};
   default:set3_code=9'h000;
  endcase
 endfunction
 // set3_default: {key, typematic, break} of a set 3 code, the default key
 // state column: Typematic 10, Make/Break 01, Make only 00.
 function automatic [2:0] set3_default(input [7:0] code);
  case(code)
   8'h07:set3_default={1'b1,2'b00};
   8'h08:set3_default={1'b1,2'b00};
   8'h0d:set3_default={1'b1,2'b10};
   8'h0e:set3_default={1'b1,2'b10};
   8'h0f:set3_default={1'b1,2'b00};
   8'h11:set3_default={1'b1,2'b01};
   8'h12:set3_default={1'b1,2'b01};
   8'h13:set3_default={1'b1,2'b10};
   8'h14:set3_default={1'b1,2'b01};
   8'h15:set3_default={1'b1,2'b10};
   8'h16:set3_default={1'b1,2'b10};
   8'h17:set3_default={1'b1,2'b00};
   8'h19:set3_default={1'b1,2'b01};
   8'h1a:set3_default={1'b1,2'b10};
   8'h1b:set3_default={1'b1,2'b10};
   8'h1c:set3_default={1'b1,2'b10};
   8'h1d:set3_default={1'b1,2'b10};
   8'h1e:set3_default={1'b1,2'b10};
   8'h1f:set3_default={1'b1,2'b00};
   8'h21:set3_default={1'b1,2'b10};
   8'h22:set3_default={1'b1,2'b10};
   8'h23:set3_default={1'b1,2'b10};
   8'h24:set3_default={1'b1,2'b10};
   8'h25:set3_default={1'b1,2'b10};
   8'h26:set3_default={1'b1,2'b10};
   8'h27:set3_default={1'b1,2'b00};
   8'h29:set3_default={1'b1,2'b10};
   8'h2a:set3_default={1'b1,2'b10};
   8'h2b:set3_default={1'b1,2'b10};
   8'h2c:set3_default={1'b1,2'b10};
   8'h2d:set3_default={1'b1,2'b10};
   8'h2e:set3_default={1'b1,2'b10};
   8'h2f:set3_default={1'b1,2'b00};
   8'h31:set3_default={1'b1,2'b10};
   8'h32:set3_default={1'b1,2'b10};
   8'h33:set3_default={1'b1,2'b10};
   8'h34:set3_default={1'b1,2'b10};
   8'h35:set3_default={1'b1,2'b10};
   8'h36:set3_default={1'b1,2'b10};
   8'h37:set3_default={1'b1,2'b00};
   8'h39:set3_default={1'b1,2'b00};
   8'h3a:set3_default={1'b1,2'b10};
   8'h3b:set3_default={1'b1,2'b10};
   8'h3c:set3_default={1'b1,2'b10};
   8'h3d:set3_default={1'b1,2'b10};
   8'h3e:set3_default={1'b1,2'b10};
   8'h3f:set3_default={1'b1,2'b00};
   8'h41:set3_default={1'b1,2'b10};
   8'h42:set3_default={1'b1,2'b10};
   8'h43:set3_default={1'b1,2'b10};
   8'h44:set3_default={1'b1,2'b10};
   8'h45:set3_default={1'b1,2'b10};
   8'h46:set3_default={1'b1,2'b10};
   8'h47:set3_default={1'b1,2'b00};
   8'h49:set3_default={1'b1,2'b10};
   8'h4a:set3_default={1'b1,2'b10};
   8'h4b:set3_default={1'b1,2'b10};
   8'h4c:set3_default={1'b1,2'b10};
   8'h4d:set3_default={1'b1,2'b10};
   8'h4e:set3_default={1'b1,2'b10};
   8'h4f:set3_default={1'b1,2'b00};
   8'h52:set3_default={1'b1,2'b10};
   8'h53:set3_default={1'b1,2'b10};
   8'h54:set3_default={1'b1,2'b10};
   8'h55:set3_default={1'b1,2'b10};
   8'h56:set3_default={1'b1,2'b00};
   8'h57:set3_default={1'b1,2'b00};
   8'h58:set3_default={1'b1,2'b00};
   8'h59:set3_default={1'b1,2'b01};
   8'h5a:set3_default={1'b1,2'b10};
   8'h5b:set3_default={1'b1,2'b10};
   8'h5c:set3_default={1'b1,2'b10};
   8'h5e:set3_default={1'b1,2'b00};
   8'h5f:set3_default={1'b1,2'b00};
   8'h60:set3_default={1'b1,2'b10};
   8'h61:set3_default={1'b1,2'b10};
   8'h62:set3_default={1'b1,2'b00};
   8'h63:set3_default={1'b1,2'b10};
   8'h64:set3_default={1'b1,2'b10};
   8'h65:set3_default={1'b1,2'b00};
   8'h66:set3_default={1'b1,2'b10};
   8'h67:set3_default={1'b1,2'b00};
   8'h69:set3_default={1'b1,2'b00};
   8'h6a:set3_default={1'b1,2'b10};
   8'h6b:set3_default={1'b1,2'b00};
   8'h6c:set3_default={1'b1,2'b00};
   8'h6d:set3_default={1'b1,2'b00};
   8'h6e:set3_default={1'b1,2'b00};
   8'h6f:set3_default={1'b1,2'b00};
   8'h70:set3_default={1'b1,2'b00};
   8'h71:set3_default={1'b1,2'b00};
   8'h72:set3_default={1'b1,2'b00};
   8'h73:set3_default={1'b1,2'b00};
   8'h74:set3_default={1'b1,2'b00};
   8'h75:set3_default={1'b1,2'b00};
   8'h76:set3_default={1'b1,2'b00};
   8'h77:set3_default={1'b1,2'b00};
   8'h79:set3_default={1'b1,2'b00};
   8'h7a:set3_default={1'b1,2'b00};
   8'h7c:set3_default={1'b1,2'b10};
   8'h7d:set3_default={1'b1,2'b00};
   8'h7e:set3_default={1'b1,2'b00};
   8'h84:set3_default={1'b1,2'b00};
   default:set3_default=3'b000;
  endcase
 endfunction

 // Set 3 key types, indexed by bits 6-0 of the set 3 code (84h at 04h, which
 // is no set 3 code): typematic and break.
 function automatic [127:0] default_types(input bit_select);
  integer k;reg [2:0] entry;
  begin
   for(k=0;k<128;k=k+1)begin entry=set3_default(k==4?8'h84:8'(k));default_types[k]=bit_select?entry[1]:entry[0];end
  end
 endfunction
 localparam [127:0] DEFAULT_TYPEMATIC=default_types(1),DEFAULT_BREAK=default_types(0);
 reg [127:0] key_typematic=DEFAULT_TYPEMATIC,key_break=DEFAULT_BREAK;reg typ_set3=0;
 wire [2:0] identified=set3_default(command_data);
 // ---- Typematic key: the last make seen in the set 2 key events.
 reg in_e0=0,in_f0=0;reg [2:0] pause_left=0;
 wire [19:0] typ_delay=20'd250000*({18'b0,typematic[6:5]}+20'd1);
 wire [19:0] typ_period=20'd4170*(({17'b0,typematic[2:0]}+20'd8)<<typematic[4:3]);
 wire typ_due=typ_active&&typ_timer==0;
 // A repeat: E0h (if the key has it) and then the make code, never between
 // the bytes of a key event.
 wire event_take=event_valid&&event_ready;
 wire set3=code_set==3;
 wire start_repeat=typ_due&&scan_out&&!inhibited&&!repeat_tail&&!pend&&!event_valid&&!in_e0&&!in_f0&&pause_left==0&&(!set3||typ_set3);
 wire [7:0] stream_byte=repeat_tail?typ_code:start_repeat?(typ_e0?8'he0:typ_code):event_data;
 wire stream_valid=repeat_tail||start_repeat||event_take;
 // ---- Set 1: the code of the key; F0h only marks the next code as a break.
 reg out_f0=0;wire [7:0] translated;
 pcs286_set2_to_set1 set1_codes(.scan_in(stream_byte),.scan_out(translated));
 wire set1=code_set==1;
 wire hide=set1&&stream_byte==8'hf0;
 // ---- Set 3: the prefixes of the stream byte (a repeat is E0h, if the key
 // has it, and the make code), its set 3 code and the bytes it gives.
 wire ctx_e0=repeat_tail?1'b1:start_repeat?1'b0:in_e0;
 wire ctx_f0=!(repeat_tail||start_repeat)&&in_f0;
 wire [8:0] s3=set3_code({ctx_e0,stream_byte});
 wire pause_start=event_take&&pause_left==0&&event_data==8'he1;
 wire pause_end=event_take&&pause_left==1;
 wire in_pause=pause_left!=0;
 wire s3_break=pause_end||!pause_start&&!in_pause&&ctx_f0;
 wire s3_send=pause_start||pause_end&&key_break[7'h62]||!pause_start&&!in_pause&&s3[8]&&(!ctx_f0||key_break[s3[6:0]]);
 wire [7:0] s3_first=pause_start?8'h62:s3_break?8'hf0:s3[7:0];
 wire [7:0] s3_second=pause_end?8'h62:s3[7:0];
 wire send=set3?s3_send:!hide;
 wire [7:0] stream_out=set3?s3_first:set1?translated|{out_f0,7'b0}:stream_byte;
 // A byte for the buffer: the second byte of a set 3 break, or a stream byte.
 wire push_valid=pend||stream_valid&&scan_out&&send;
 wire [7:0] push_data=pend?pend_code:stream_out;
 reg [23:0] next_replies;reg [2:0] next_count;reg pop_scan,push,clear;
 always @(posedge clk)begin
  if(reset)begin
   head<=0;tail<=0;count<=0;overrun<=0;replies<=0;reply_count<=0;option_for<=0;last_byte<=8'hfe;
   typematic<=8'h2b;code_set<=2;resend_pending<=0;reset_ack_pending<=0;identifying<=0;
   bat<=POWER_ON;scanning<=POR_TICKS==0;leds<=0;
   in_e0<=0;in_f0<=0;pause_left<=0;typ_active<=0;typ_e0<=0;typ_code<=0;typ_timer<=0;repeat_tail<=0;out_f0<=0;
   pend<=0;pend_code<=0;typ_set3<=0;key_typematic<=DEFAULT_TYPEMATIC;key_break<=DEFAULT_BREAK;
  end else begin
   // Key events: Pause (E1h and seven bytes) is no typematic key; a make
   // starts the delay, the break of the typematic key ends it.
   if(event_take)begin
    if(pause_left!=0)pause_left<=pause_left-1'b1;
    else if(event_data==8'he1)pause_left<=3'd7;
    else if(event_data==8'he0)in_e0<=1;
    else if(event_data==8'hf0)in_f0<=1;
    else begin
     in_e0<=0;in_f0<=0;
     if(in_f0)begin if(typ_active&&typ_code==event_data&&typ_e0==in_e0)typ_active<=0;end
     else begin typ_active<=1;typ_e0<=in_e0;typ_code<=event_data;typ_timer<=typ_delay;typ_set3<=s3[8]&&key_typematic[s3[6:0]];end
    end
   end else if(tick&&typ_active&&typ_timer!=0)typ_timer<=typ_timer-1'b1;
   if(start_repeat)begin typ_timer<=typ_period;repeat_tail<=typ_e0;end
   else if(repeat_tail)repeat_tail<=0;
   if(stream_valid&&scan_out)out_f0<=hide;
   if(stream_valid&&scan_out&&set3&&s3_send&&s3_break)begin pend<=1;pend_code<=s3_second;end else pend<=0;
   next_replies=replies;next_count={1'b0,reply_count};
   pop_scan=data_valid&&data_ready&&!answer_selected;clear=0;
   push=push_valid&&!overrun&&count!=16;
   if(data_valid&&data_ready)begin
    if(data!=8'hfe)last_byte<=data;
    if(resend_pending)resend_pending<=0;
    else if(reply_count!=0)begin
     next_replies=replies>>8;next_count={1'b0,reply_count}-1'b1;
     if(identifying&&reply_count==1)identifying<=0;
     if(reset_ack_pending)begin reset_ack_pending<=0;bat<=BAT_TICKS;leds<=3'b111;scanning<=0;end
    end else if(count==0)overrun<=0;
   end
   if(push_valid&&!overrun&&count==16)overrun<=1;
   if(tick&&in_bat)begin
    if(bat==1)begin
     next_replies[next_count*8+:8]=8'haa;next_count=next_count+1'b1;
     scanning<=1;leds<=0;code_set<=2;typematic<=8'h2b;typ_active<=0;out_f0<=0;
     key_typematic<=DEFAULT_TYPEMATIC;key_break<=DEFAULT_BREAK;
    end
    if(bat==BAT_TICKS+1)leds<=3'b111;
    bat<=bat-1'b1;
   end
   if(command_valid&&command_ready)begin
    if(command_data==8'hfe)resend_pending<=1;
    else begin
     next_replies=24'h0000fa;next_count=1;resend_pending<=0;reset_ack_pending<=0;
     if(option_for!=0&&command_data<8'hed)begin
      if(option_for==8'hed)begin
       if(command_data[7:3]!=0)next_replies=24'h0000fe;
       else begin leds<=command_data[2:0];option_for<=0;end
      end else if(option_for==8'hf3)begin
       if(command_data[7])next_replies=24'h0000fe;
       else begin typematic<=command_data;option_for<=0;end
      end else if(option_for==8'hf0)begin
       if(command_data==0)begin next_replies={14'b0,code_set,8'hfa};next_count=2;option_for<=0;end
       else if(command_data<=3)begin code_set<=command_data[1:0];option_for<=0;end
       else next_replies=24'h0000fe;
      end
      // FBh-FDh: key identifications, set 3 codes, until a command.
      else if(identified[2])begin
       key_typematic[command_data[6:0]]<=option_for==8'hfb;key_break[command_data[6:0]]<=option_for==8'hfc;
      end
     end else begin
      option_for<=0;identifying<=0;
      case(command_data)
       8'hed,8'hf3:option_for<=command_data;
       8'hf0:begin option_for<=8'hf0;clear=1;typ_active<=0;out_f0<=0;end
       8'hfb,8'hfc,8'hfd:begin option_for<=command_data;clear=1;end
       8'hee:next_replies=24'h0000ee;
       8'hf2:begin next_replies=24'h83abfa;next_count=3;identifying<=1;end
       8'hf4:begin scanning<=1;clear=1;end
       8'hf5:begin scanning<=0;clear=1;typematic<=8'h2b;typ_active<=0;key_typematic<=DEFAULT_TYPEMATIC;key_break<=DEFAULT_BREAK;end
       8'hf6:begin scanning<=1;clear=1;typematic<=8'h2b;typ_active<=0;key_typematic<=DEFAULT_TYPEMATIC;key_break<=DEFAULT_BREAK;end
       // F7h typematic, F8h make/break, F9h make, FAh typematic/make/break.
       8'hf7,8'hf8,8'hf9,8'hfa:begin
        clear=1;key_typematic<={128{command_data==8'hf7||command_data==8'hfa}};key_break<={128{command_data==8'hf8||command_data==8'hfa}};
       end
       8'hff:reset_ack_pending<=1;
       default:next_replies=24'h0000fe;
      endcase
     end
    end
   end
   if(clear)begin head<=0;tail<=0;count<=0;overrun<=0;pend<=0;end
   else begin
    if(pop_scan&&count!=0)head<=head+1'b1;
    if(push)begin fifo[tail]<=push_data;tail<=tail+1'b1;end
    count<=count+{4'b0,push}-{4'b0,pop_scan&&count!=0};
   end
   replies<=next_replies;reply_count<=next_count[1:0];
  end
 end
endmodule

// The board keyboard. Its key events come from the host keyboard, which
// waits while the keyboard buffer is full (HOLD_WHEN_FULL). PRIORITY_RESPONSES
// is kept for the compositions that set it and has no effect. COMPACT=1 takes
// pcs286_set2_keyboard_compact, the same keyboard in less logic.
module pcs286_keyboard_select #(parameter PRIORITY_RESPONSES=0,POR_TICKS=150000,BAT_TICKS=300000,HOLD_WHEN_FULL=1,KEYBOARD_102=0,COMPACT=0)(
 input wire clk,reset,tick,inhibited,
 input wire command_valid,output wire command_ready,input wire [7:0] command_data,
 input wire event_valid,output wire event_ready,input wire [7:0] event_data,
 output wire data_valid,input wire data_ready,output wire [7:0] data,
 output wire scanning,output wire [2:0] leds
);
 generate if(COMPACT)begin:compact
  pcs286_set2_keyboard_compact #(.POR_TICKS(POR_TICKS),.BAT_TICKS(BAT_TICKS),.HOLD_WHEN_FULL(HOLD_WHEN_FULL),.KEYBOARD_102(KEYBOARD_102)) peer(.clk(clk),.reset(reset),.tick(tick),.inhibited(inhibited),.command_valid(command_valid),.command_ready(command_ready),.command_data(command_data),.event_valid(event_valid),.event_ready(event_ready),.event_data(event_data),.data_valid(data_valid),.data_ready(data_ready),.data(data),.scanning(scanning),.leds(leds));
 end else begin:direct
  pcs286_set2_keyboard #(.POR_TICKS(POR_TICKS),.BAT_TICKS(BAT_TICKS),.HOLD_WHEN_FULL(HOLD_WHEN_FULL),.KEYBOARD_102(KEYBOARD_102)) peer(.*);
 end endgenerate
endmodule
