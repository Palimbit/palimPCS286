// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The keyboard of pcs286_set2_keyboard (see there for its sources and
// behaviour) in less logic: one byte at a time in several clocks, with the
// code tables in one block RAM and the key types and the 16-byte buffer in
// another. The bytes sent are the same. What differs is time inside the
// keyboard: a key event takes up to 4 clocks, a command 3, and a command
// that sets all key types holds the next command and key event for 512
// clocks (its answer goes out at once).
`timescale 1ns/1ps
module pcs286_set2_keyboard_compact #(parameter POR_TICKS=150000,BAT_TICKS=300000,HOLD_WHEN_FULL=0,KEYBOARD_102=0)(
 input wire clk,reset,tick,inhibited,
 input wire command_valid,output wire command_ready,input wire [7:0] command_data,
 input wire event_valid,output wire event_ready,input wire [7:0] event_data,
 output wire data_valid,input wire data_ready,output reg [7:0] data,
 output reg scanning=POR_TICKS==0,output reg [2:0] leds=0
);
 initial if(POR_TICKS>524287||BAT_TICKS>524287||BAT_TICKS<1)$fatal(1,"unsupported keyboard timing");
 localparam [2:0] IDLE=0,LOOK=1,KEY=2,TYPE=3,SECOND=4,COMMAND=5,FILL=6,FILL_WRITE=7;
 reg [2:0] state=FILL;reg is_command=0,repeating=0;reg [7:0] code=0;
 // ---- Answers: the byte in turn, and what follows the acknowledge.
 localparam [2:0] A_NONE=0,A_ACK=1,A_AGAIN=2,A_ECHO=3,A_PASSED=4,A_ID1=5,A_ID2=6,A_SET=7;
 localparam [1:0] F_NONE=0,F_ID=1,F_SET=2,F_RESET=3;
 reg [2:0] answer=A_NONE;reg [1:0] follow=F_NONE;reg resend=0;reg [7:0] last_byte=8'hfe;
 // ---- Command options: the command that waits for one.
 localparam [2:0] O_NONE=0,O_LEDS=1,O_RATE=2,O_SET=3,O_KEYS=4;
 reg [2:0] option=O_NONE;reg [6:0] rate=7'h2b;reg [1:0] code_set=2;
 // The type FILL or an O_KEYS option writes, or the default types.
 reg fill_default=1;reg [1:0] fill_type=0;
 // ---- Timer: units x step, in ticks. Power-on delay, assurance test,
 // typematic delay (units of 250 ms) and period (units of 4.17 ms).
 reg in_bat=POR_TICKS!=0,power_on=1,period=0,load=1;reg [6:0] units=1;reg [18:0] step=0;
 localparam [18:0] POR_STEP=POR_TICKS==0?19'd0:19'(POR_TICKS-1),BAT_STEP=19'(BAT_TICKS-1);
 wire [18:0] step_length=in_bat?(power_on?POR_STEP:BAT_STEP):period?19'd4169:19'd249999;
 wire due=units==0&&!load;
 // ---- Key context and the typematic key.
 reg in_e0=0,in_f0=0;reg [2:0] pause_left=0;
 reg typ_active=0,typ_e0=0;reg [7:0] typ_code=0;
 wire set3=code_set==3,set1=code_set==1;
 wire scan_out=scanning&&option==O_NONE&&follow!=F_ID&&follow!=F_RESET&&!in_bat;
 wire holding=scanning&&!in_bat&&follow!=F_RESET&&(option!=O_NONE||follow==F_ID);
 // ---- Tables.
 wire [8:0] entry;
 wire table_types=is_command||state==FILL||state==FILL_WRITE;
 pcs286_keyboard_tables #(.KEYBOARD_102(KEYBOARD_102)) tables(.clk(clk),
  .address({!set3||table_types,table_types||set3&&in_e0,code}),.q(entry));
 // ---- Key types (00h-7Fh, by bits 6-0 of the set 3 code) and buffer
 // (80h-9Fh). The 17th place of the buffer takes the overrun code.
 (* ramstyle="M9K, no_rw_check" *) reg [7:0] store[0:255];reg [7:0] stored;
 reg [4:0] head=0,tail=0;reg fresh=0,overrun=0;
 wire [4:0] count=tail-head;
 wire full=count[4];
 wire is_e0=code==8'he0,is_e1=code==8'he1,is_f0=code==8'hf0;
 wire in_pause=pause_left!=0,pause_end=pause_left==1;
 wire prefix=is_e0||is_f0||in_pause&&!pause_end;
 wire key=!prefix&&!is_e1&&!in_pause;
 wire send_break=state==TYPE&&in_f0;
 wire push=scan_out&&(state==KEY&&!set3&&!(set1&&is_f0)||state==TYPE&&(!in_f0||stored[0])||state==SECOND);
 wire write_type=entry[2]&&(state==FILL_WRITE||state==COMMAND&&option==O_KEYS&&code<8'hed);
 wire [7:0] pushed=full?{8{set1}}:send_break?8'hf0:set1||set3?{entry[7]||set1&&in_f0,entry[6:0]}:code;
 always @(posedge clk)begin
  if(push&&!overrun||write_type)
   store[write_type?{1'b0,code[6:0]}:{3'b100,tail}]<=write_type?{6'b0,fill_default?entry[1:0]:fill_type}:pushed;
  stored<=store[state==KEY?{1'b0,entry[6:0]}:{3'b100,head}];
 end
 // ---- To the controller.
 wire answering=resend||answer!=A_NONE;
 assign data_valid=!reset&&!inhibited&&!is_command&&(answering||scan_out&&fresh);
 always @*
  if(resend)data=last_byte;
  else case(answer)
   A_ACK:data=8'hfa;A_AGAIN:data=8'hfe;A_ECHO:data=8'hee;A_PASSED:data=8'haa;
   A_ID1:data=8'hab;A_ID2:data=8'h83;A_SET:data={6'b0,code_set};
   default:data=stored;
  endcase
 wire sent=data_valid&&data_ready;
 // ---- One thing at a time.
 wire timed=in_bat&&due;
 wire take_command=command_valid&&command_ready,take_event=event_valid&&event_ready;
 assign command_ready=!reset&&state==IDLE&&!in_bat;
 assign event_ready=!reset&&state==IDLE&&!timed&&!(command_valid&&!in_bat)&&!holding&&!(HOLD_WHEN_FULL&&scan_out&&full&&(count[0]||!overrun));
 wire start_repeat=typ_active&&due&&scan_out&&!inhibited&&!event_valid&&!in_e0&&!in_f0;
 wire finish=state==KEY&&(!set3||prefix||!entry[8])||state==TYPE&&!(in_f0&&stored[0])||state==SECOND;
 always @(posedge clk)
  if(reset)begin
   state<=FILL;is_command<=0;repeating<=0;code<=0;answer<=A_NONE;follow<=F_NONE;resend<=0;last_byte<=8'hfe;
   option<=O_NONE;rate<=7'h2b;code_set<=2;fill_default<=1;in_bat<=POR_TICKS!=0;power_on<=1;period<=0;load<=1;
   in_e0<=0;in_f0<=0;pause_left<=0;typ_active<=0;head<=0;tail<=0;fresh<=0;overrun<=0;scanning<=POR_TICKS==0;leds<=0;
  end else begin
   load<=0;
   if(load)begin
    step<=step_length;
    units<=in_bat?7'd1:period?{3'b0,1'b1,rate[2:0]}<<rate[4:3]:{5'b0,rate[6:5]}+7'd1;
   end else if(tick&&units!=0)begin
    if(step==0)begin step<=step_length;units<=units-1'b1;end else step<=step-1'b1;
   end
   fresh<=state!=KEY&&!is_command&&count!=0&&!(sent&&!answering);
   if(push&&!overrun)begin tail<=tail+1'b1;overrun<=full;end
   if(sent)begin
    if(data!=8'hfe)last_byte<=data;
    if(resend)resend<=0;
    else case(answer)
     A_NONE:begin head<=head+1'b1;if(count==1)overrun<=0;end
     A_ACK:begin
      answer<=follow==F_ID?A_ID1:follow==F_SET?A_SET:A_NONE;
      if(follow==F_RESET)begin follow<=F_NONE;in_bat<=1;power_on<=0;load<=1;leds<=3'b111;scanning<=0;end
     end
     A_ID1:answer<=A_ID2;
     default:begin answer<=A_NONE;follow<=F_NONE;end
    endcase
   end
   case(state)
    IDLE:begin
     code<=take_command?command_data:event_valid?event_data:typ_e0?8'he0:typ_code;
     is_command<=take_command;repeating<=0;
     if(timed)begin
      if(power_on)begin power_on<=0;load<=1;leds<=3'b111;end
      else begin
       in_bat<=0;answer<=A_PASSED;scanning<=1;leds<=0;code_set<=2;rate<=7'h2b;typ_active<=0;
       fill_default<=1;code<=0;state<=FILL;
      end
     end else if(take_command||take_event)state<=LOOK;
     else if(start_repeat&&!command_valid)begin repeating<=1;state<=LOOK;end
    end
    LOOK:state<=is_command?COMMAND:KEY;
    KEY:if(!finish)state<=TYPE;
    TYPE:if(!finish)state<=SECOND;
    FILL:state<=FILL_WRITE;
    FILL_WRITE:begin code<=code+1'b1;state<=(&code)?IDLE:FILL;end
    COMMAND:begin
     state<=IDLE;is_command<=0;
     if(code==8'hfe)resend<=1;
     else begin
      answer<=A_ACK;follow<=F_NONE;resend<=0;
      if(option!=O_NONE&&code<8'hed)case(option)
       O_LEDS:if(code[7:3]!=0)answer<=A_AGAIN;else begin leds<=code[2:0];option<=O_NONE;end
       O_RATE:if(code[7])answer<=A_AGAIN;else begin rate<=code[6:0];option<=O_NONE;end
       O_SET:if(code[7:2]!=0)answer<=A_AGAIN;
        else begin option<=O_NONE;if(code[1:0]==0)follow<=F_SET;else code_set<=code[1:0];end
       default:begin end // the key types: write_type
      endcase else begin
       option<=O_NONE;
       // F7h typematic, F8h make/break, F9h make, FAh typematic/make/break;
       // FBh, FCh, FDh the first three for single keys.
       if(code>=8'hf5)begin
        fill_type<={code[1]&&(code[0]||code[3]),!code[0]&&!code[2]||code[3]&&!code[1]&&!code[0]};fill_default<=code<8'hf7;
       end
       case(code)
        8'hed:option<=O_LEDS;
        8'hf3:option<=O_RATE;
        8'hf0:begin option<=O_SET;typ_active<=0;end
        8'hfb,8'hfc,8'hfd:option<=O_KEYS;
        8'hee:answer<=A_ECHO;
        8'hf2:follow<=F_ID;
        8'hf4:scanning<=1;
        8'hf5,8'hf6:begin scanning<=code[1];rate<=7'h2b;typ_active<=0;code<=0;state<=FILL;end
        8'hf7,8'hf8,8'hf9,8'hfa:begin code<=0;state<=FILL;end
        8'hff:follow<=F_RESET;
        default:answer<=A_AGAIN;
       endcase
       if(code==8'hf0||code>=8'hf4&&code<=8'hfd)begin head<=0;tail<=0;overrun<=0;end
      end
     end
    end
    default:begin end
   endcase
   if(finish)begin
    in_f0<=is_f0;in_e0<=is_e0||is_e1||is_f0&&in_e0||in_pause&&!pause_end;
    if(in_pause)pause_left<=pause_left-1'b1;else if(is_e1)pause_left<=3'd7;
    if(key)begin
     // A make starts the delay, a repeat the period; the break of the
     // typematic key ends it.
     if(in_f0)begin if(typ_code==code&&typ_e0==in_e0)typ_active<=0;end
     else begin
      typ_code<=code;typ_e0<=in_e0;period<=repeating;if(!in_bat)load<=1;
      if(!repeating)typ_active<=!set3||state==TYPE&&stored[1];
     end
    end
    // A repeat of an E0h key: the code comes after the prefix.
    code<=typ_code;state<=repeating&&is_e0?LOOK:IDLE;
   end
  end
endmodule
