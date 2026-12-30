// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// HPS write ACK means data fetched, not FileWrite completed. Verify by readback.
// The host moves one whole sector or changes an image, never both at once, and
// tells of the change after it: a request it has not started when img_mounted
// rises would be served from the new image. It is taken back at that edge and
// answered with an error, also one about to go out; the service goes on.
// The host also serves nothing for about a second while an image is taken out
// with its menu. After TIMEOUT_CYCLES the machine gets error 6 and the request
// becomes late: it stays up until the host serves it or its image changes, what
// it moves is dropped, and no other request is taken before that. A late write
// is answered with the error although the host may still store the sector.
// Only an answer that breaks the protocol stops the service (quarantined).
module mister_pcs86_image_rw_worker #(parameter TIMEOUT_CYCLES=28125000)(
 input wire clk,reset_n,pending,writing,cancel,input wire [2:0] img_mounted,input wire [1:0] unit,
 input wire [31:0] lba,token,
 output wire [8:0] worker_read_addr,input wire [7:0] worker_read_data,
 output wire idle,output reg quarantined=0,
 output reg [2:0] sd_rd=0,sd_wr=0,output wire [31:0] sd_lba,
 output wire [7:0] sd_buff_din,
 input wire [2:0] sd_ack,input wire sd_buff_wr,
 input wire [13:0] sd_buff_addr,input wire [7:0] sd_buff_dout,
 output reg reply_valid=0,output reg [31:0] reply_token=0,
 output reg [7:0] reply_error=0,
 output reg data_valid=0,output reg [7:0] data_byte=0,
 output reg packet_end=0
);
 localparam IDLE=0,COPY_WAIT=1,COPY_BYTE=2,W_ACK=3,W_DATA=4,W_DRAIN=5,
            R_ACK=6,R_DATA=7,R_DRAIN=8,READ_WAIT=9,READ_SEND=10,RELEASE=11;
 reg [3:0] state=IDLE;
 reg [1:0] owner=0;reg [31:0] address=0,timer=0;
 reg op_write=0,invalidated=0,bad=0,mismatch=0,compare_pending=0,late=0;
 reg [7:0] compared_byte=0,expected_q=0,buffer_q=0;
 reg [9:0] count=0;reg [13:0] last_out_addr=0;
 reg [3:0] quiet=0;reg [8:0] index=0;
 (* ramstyle="M10K" *) reg [7:0] buffer[0:511],expected[0:511];
 assign sd_lba=address;assign sd_buff_din=expected_q;
 assign worker_read_addr=index;
 assign idle=state==IDLE && !quarantined && !(|sd_ack) && !sd_buff_wr;
 wire active=state>=W_ACK && state<=R_DRAIN;
 wire reading=state==R_ACK || state==R_DATA || state==R_DRAIN;
 // Address resets on unrelated later HPS commands are not outgoing bytes.
 wire sending=state==W_DATA;
 wire [2:0] owner_mask=3'b001<<owner;
 wire changed=cancel || (|(img_mounted & owner_mask));
 wire stale=changed || invalidated || (!pending && !late);
 task finish;
  input [7:0] code;
  begin sd_rd<=0;sd_wr<=0;reply_valid<=!late;reply_error<=code;state<=RELEASE;end
 endtask
 always @(posedge clk)begin
  buffer_q<=buffer[index];expected_q<=expected[sd_buff_addr[8:0]];
  if(reset_n && state==COPY_BYTE)expected[index]<=worker_read_data;
  reply_valid<=0;data_valid<=0;packet_end<=0;
  compare_pending<=reset_n && op_write && reading && sd_buff_wr;
  if(!reset_n)begin
   state<=IDLE;owner<=0;address<=0;timer<=0;count<=0;bad<=0;mismatch<=0;
   op_write<=0;invalidated<=0;late<=0;compare_pending<=0;compared_byte<=0;
   quiet<=0;index<=0;last_out_addr<=0;sd_rd<=0;sd_wr<=0;
   quarantined<=0;reply_token<=0;reply_error<=0;data_byte<=0;
  end else begin
   if(compare_pending && expected_q!=compared_byte)mismatch<=1;
   if(changed && state!=IDLE && state!=RELEASE)invalidated<=1;
   if(active)begin
    timer<=timer+1'b1;
    if(sd_buff_wr)begin
     quiet<=0;
     if(reading && count<512 && sd_buff_addr=={4'b0,count})begin
      if(!op_write)buffer[count[8:0]]<=sd_buff_dout;
      compared_byte<=sd_buff_dout;count<=count+1'b1;
     end else bad<=1;
    end
   end
   if(sending && sd_buff_addr!=last_out_addr)begin
    if(sd_buff_addr==last_out_addr+1'b1 && sd_buff_addr<=512)last_out_addr<=sd_buff_addr;
    else bad<=1;
   end
   case(state)
    IDLE:if(!quarantined)begin
     if((|sd_ack) || sd_buff_wr)quarantined<=1;
     else if(pending && unit<3)begin
      owner<=unit;address<=lba;reply_token<=token;reply_error<=0;
      count<=0;bad<=0;mismatch<=0;timer<=0;quiet<=0;index<=0;
      op_write<=writing;invalidated<=0;late<=0;last_out_addr<=0;
      if(writing)state<=COPY_WAIT;
      else begin sd_rd<=3'b001<<unit;state<=R_ACK;end
     end
    end
    COPY_WAIT:if(stale)finish(4);else state<=COPY_BYTE;
    COPY_BYTE:if(stale)finish(4);
     else if(index==511)begin sd_wr<=owner_mask;timer<=0;state<=W_ACK;end
     else begin index<=index+1'b1;state<=COPY_WAIT;end
    W_ACK:if(sd_ack[owner])begin sd_wr<=0;last_out_addr<=0;state<=W_DATA;end
     else if(stale)finish(4);// waiting
    W_DATA:if(!sd_ack[owner])begin quiet<=0;state<=W_DRAIN;end
    W_DRAIN:begin
     if((|sd_ack) || sd_buff_wr)quiet<=0;
     else if(quiet==8)begin
      if(stale)finish(4);
      else if(last_out_addr!=512 || bad)begin quarantined<=1;finish(5);end
      else if(late)finish(6);
      else begin sd_rd<=owner_mask;count<=0;bad<=0;mismatch<=0;timer<=0;quiet<=0;state<=R_ACK;end
     end else quiet<=quiet+1'b1;
    end
    R_ACK:begin
     if(sd_buff_wr && !sd_ack[owner])bad<=1;
     if(sd_ack[owner])begin sd_rd<=0;state<=R_DATA;end
     else if(stale)finish(4);
    end
    R_DATA:if(!sd_ack[owner])begin quiet<=0;state<=R_DRAIN;end
    R_DRAIN:begin
     if((|sd_ack) || sd_buff_wr)quiet<=0;
     else if(quiet==8)begin
      if(stale)finish(4);
      else if(count!=512 || bad)begin if(op_write)quarantined<=1;finish(5);end
      else if(op_write && mismatch)begin quarantined<=1;finish(3);end
      else if(op_write || late)finish(0);
      else begin reply_valid<=1;reply_error<=0;index<=0;state<=READ_WAIT;end
     end else quiet<=quiet+1'b1;
    end
    READ_WAIT:state<=READ_SEND;
    READ_SEND:begin
     data_valid<=1;data_byte<=buffer_q;
     if(index==511)begin packet_end<=1;state<=RELEASE;end
     else begin index<=index+1'b1;state<=READ_WAIT;end
    end
    RELEASE:if(!pending)state<=IDLE;
   endcase
   if(active && (|(sd_ack & ~owner_mask)))begin quarantined<=1;finish(3);end
   else if(active && !late && timer==TIMEOUT_CYCLES-1)begin late<=1;reply_valid<=1;reply_error<=6;end
  end
 end
endmodule
