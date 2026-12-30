// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// A standard PS/2 mouse (three buttons, 3-byte packets) on the auxiliary
// device connector of the keyboard controller. The IBM mouse technical
// reference was not available: every behaviour here is `unknown` provenance,
// written from two secondary descriptions of the device:
//  [S1] A. Brouwer, "Keyboard scancodes", section 13 "The PS/2 Mouse";
//  [S2] A. Chapweske, "The PS/2 Mouse Interface".
// The line is modelled byte by byte, as the keyboard: a byte goes to the
// controller only while the controller does not hold the clock low
// (inhibited); bytes from the controller arrive as commands.
// - Packet [S1 13.3, S2]: byte 1 {Y overflow, X overflow, Y sign, X sign, 1,
//   middle, right, left}, byte 2 X movement, byte 3 Y movement (9-bit two's
//   complement with the signs). The counters hold the movement since the
//   last packet, from -256 to +255; beyond that they stay at the limit and
//   the overflow bit is set [S2]. A packet, and every command other than FEh,
//   clears the counters [S2].
// - Modes [S1 13.1, S2]: stream (default) and remote. In stream mode with
//   reporting enabled a packet is sent when the counters or the buttons have
//   changed, at most once per sample period (1/rate) and only when nothing
//   else waits to be sent. 2:1 scaling applies to stream packets only:
//   0,1,2,3,4,5 -> 0,1,1,3,6,9, from 6 up twice the value [S1 13.2, S2].
//   Wrap mode echoes each byte except ECh (leave, ACK) and FFh (reset).
// - Commands [S1 13.4, S2]: every command and data byte is answered FAh,
//   except FEh. FFh reset: FAh, then BAT_TICKS after the controller has taken
//   it, AAh 00h; defaults (100 Hz, resolution 2 = 4 counts/mm, 1:1, stream,
//   reporting disabled). F6h defaults, no test. F5h/F4h disable/enable
//   reporting. F3h xx sample rate (10, 20, 40, 60, 80, 100, 200; other
//   values FEh, the mouse keeps waiting for the rate). E8h xx resolution
//   (0-3; other values FEh, as F3h). E6h/E7h scaling 1:1/2:1. E9h status:
//   {0, remote, enabled, 2:1, 0, left, middle, right}, resolution, rate.
//   F2h: 00h (ID). EAh stream, F0h remote, EBh one packet (no scaling).
//   EEh wrap, ECh leave wrap. FEh resends the bytes of the last answer or
//   packet. Any other byte: FEh.
// - A new command drops the bytes not yet sent; commands are not taken
//   during the BAT. The mouse is powered before the board reset: no
//   power-on BAT, no AAh 00h until the host sends FFh.
// Not modelled: the FCh error after two invalid bytes, extended IDs and
// wheel protocols, parity, line contention. The movement comes from the
// board's host mouse as events (event_valid, buttons and 9-bit movement).
module pcs286_ps2_mouse #(parameter BAT_TICKS=300000)(
 input wire clk,reset,tick,inhibited,
 input wire command_valid,output wire command_ready,input wire [7:0] command_data,
 input wire event_valid,input wire [2:0] event_buttons,input wire [8:0] event_dx,event_dy,
 output wire data_valid,input wire data_ready,output wire [7:0] data,
 output wire reporting
);
 reg [31:0] out=0;reg [2:0] out_count=0;
 reg [31:0] last=32'hfe;reg [2:0] last_count=0;
 reg [7:0] rate=100,param_for=0;reg [1:0] resolution=2;
 reg scaling=0,remote=0,enabled=0,wrap=0;
 reg [2:0] buttons=0;reg buttons_changed=0;
 reg signed [9:0] count_x=0,count_y=0;reg over_x=0,over_y=0;
 reg [18:0] bat=0;reg bat_wait=0;reg [16:0] sample=0;
 wire in_bat=bat_wait||bat!=0;
 assign command_ready=!reset&&!in_bat;
 assign data_valid=!reset&&!inhibited&&out_count!=0;
 assign data=out[7:0];
 assign reporting=enabled&&!remote&&!wrap;
 initial if(BAT_TICKS<1||BAT_TICKS>524287)$fatal(1,"unsupported mouse timing");
 function automatic [16:0] period(input [7:0] r);
  case(r)
   8'd10:period=17'd100000; 8'd20:period=17'd50000; 8'd40:period=17'd25000;
   8'd60:period=17'd16667; 8'd80:period=17'd12500; 8'd200:period=17'd5000;
   default:period=17'd10000;
  endcase
 endfunction
 function automatic valid_rate(input [7:0] r);
  valid_rate=r==10||r==20||r==40||r==60||r==80||r==100||r==200;
 endfunction
 localparam signed [9:0] MAX=10'sd255,MIN=-10'sd256;
 // 2:1 scaling of one counter; the result stays within -256..+255.
 function automatic signed [9:0] scale(input signed [9:0] v);
  reg [9:0] m;reg [10:0] s;
  begin
   m=(v<0) ? -v : v;
   case(m)
    10'd0:s=0; 10'd1:s=1; 10'd2:s=1; 10'd3:s=3; 10'd4:s=6; 10'd5:s=9;
    default:s={m,1'b0};
   endcase
   if(v<0)scale=(s>11'd256) ? MIN : -$signed(s[9:0]);
   else scale=(s>11'd255) ? MAX : $signed(s[9:0]);
  end
 endfunction
 function automatic signed [9:0] saturate(input signed [10:0] v);
  saturate=(v>11'sd255) ? MAX : (v<-11'sd256) ? MIN : v[9:0];
 endfunction
 function automatic [23:0] packet(input signed [9:0] x,input signed [9:0] y,input ox,input oy,input [2:0] b);
  packet={y[7:0],x[7:0],oy,ox,y[8],x[8],1'b1,b};
 endfunction
 wire take=command_valid&&command_ready;
 wire taken=data_valid&&data_ready;
 wire moved=count_x!=0||count_y!=0||over_x||over_y||buttons_changed;
 wire send_packet=!remote&&enabled&&!wrap&&!in_bat&&param_for==0&&out_count==0&&moved&&sample==0&&!take;
 // The counters restart from zero after a packet or a command other than
 // FEh; a movement event of the same clock is added to the new count.
 wire clear=send_packet||(take&&(command_data!=8'hfe||wrap));
 wire signed [9:0] base_x=clear?10'sd0:count_x,base_y=clear?10'sd0:count_y;
 wire signed [10:0] sum_x=base_x+$signed({{2{event_dx[8]}},event_dx});
 wire signed [10:0] sum_y=base_y+$signed({{2{event_dy[8]}},event_dy});
 wire [23:0] stream_packet=scaling?packet(scale(count_x),scale(count_y),over_x,over_y,buttons):
                                   packet(count_x,count_y,over_x,over_y,buttons);
 task answer(input [31:0] bytes,input [2:0] n);
  begin out<=bytes;out_count<=n;last<=bytes;last_count<=n;end
 endtask
 task defaults;
  begin rate<=100;resolution<=2;scaling<=0;remote<=0;enabled<=0;end
 endtask
 always @(posedge clk)begin
  if(reset)begin
   out<=0;out_count<=0;last<=32'hfe;last_count<=0;param_for<=0;defaults;wrap<=0;
   buttons<=0;buttons_changed<=0;count_x<=0;count_y<=0;over_x<=0;over_y<=0;
   bat<=0;bat_wait<=0;sample<=0;
  end else begin
   if(taken)begin out<=out>>8;out_count<=out_count-1'b1;end
   if(tick&&sample!=0)sample<=sample-1'b1;
   // The BAT starts once the controller has taken the ACK of FFh.
   if(bat_wait&&out_count==0)begin bat_wait<=0;bat<=BAT_TICKS;end
   if(tick&&bat!=0)begin
    bat<=bat-1'b1;
    if(bat==1)answer(32'h00aa,2);
   end
   if(clear)begin count_x<=0;count_y<=0;over_x<=0;over_y<=0;buttons_changed<=0;end
   if(send_packet)begin answer({8'h00,stream_packet},3);sample<=period(rate);end
   if(take)begin
    if(wrap&&command_data!=8'hff)begin
     if(command_data==8'hec)begin wrap<=0;answer(32'hfa,1);end
     else answer({24'b0,command_data},1);
    end else if(param_for==8'hf3)begin
     if(valid_rate(command_data))begin rate<=command_data;param_for<=0;answer(32'hfa,1);end
     else answer(32'hfe,1);
    end else if(param_for==8'he8)begin
     if(command_data<=8'h03)begin resolution<=command_data[1:0];param_for<=0;answer(32'hfa,1);end
     else answer(32'hfe,1);
    end else case(command_data)
     8'hff:begin defaults;wrap<=0;answer(32'hfa,1);bat_wait<=1;end
     8'hfe:begin out<=last;out_count<=last_count;end
     8'hf6:begin defaults;answer(32'hfa,1);end
     8'hf5:begin enabled<=0;answer(32'hfa,1);end
     8'hf4:begin enabled<=1;answer(32'hfa,1);end
     8'hf3,8'he8:begin param_for<=command_data;answer(32'hfa,1);end
     8'hf2:answer(32'h00fa,2);
     8'hf0:begin remote<=1;answer(32'hfa,1);end
     8'hee:begin wrap<=1;answer(32'hfa,1);end
     8'hec:answer(32'hfa,1);
     8'heb:answer({packet(count_x,count_y,over_x,over_y,buttons),8'hfa},4);
     8'hea:begin remote<=0;answer(32'hfa,1);end
     8'he9:answer({rate,6'b0,resolution,1'b0,remote,enabled,scaling,1'b0,buttons[0],buttons[2],buttons[1],8'hfa},4);
     8'he7:begin scaling<=1;answer(32'hfa,1);end
     8'he6:begin scaling<=0;answer(32'hfa,1);end
     default:answer(32'hfe,1);
    endcase
   end
   if(event_valid)begin
    if(event_buttons!=buttons)buttons_changed<=1;
    buttons<=event_buttons;
    count_x<=saturate(sum_x);count_y<=saturate(sum_y);
    if((sum_x>11'sd255)||(sum_x<-11'sd256))over_x<=1;
    if((sum_y>11'sd255)||(sum_y<-11'sd256))over_y<=1;
   end
  end
 end
endmodule
