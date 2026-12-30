// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Service-clock image sector endpoint. No raw-card permission is implied.
// Worker write reply means programming finished, not merely bytes received.
// A generation change ends the operation with error 4: the worker takes back a
// request the host has not started, and the host changes no image during one.
// Unknown write outcomes quarantine until common reset.
module media_sector_rw_bridge3 #(parameter TIMEOUT_CYCLES=50000000)(
 input wire clk,reset_n,
 input wire mount_valid,mount_present,mount_writable,input wire [1:0] mount_unit,
 input wire [31:0] mount_sectors,mount_epoch,
 input wire req_valid,req_write,input wire [1:0] req_unit,input wire [31:0] req_lba,req_epoch,
 output wire req_ready,output reg rsp_valid=0,output reg [3:0] rsp_error=0,
 input wire rsp_ready,input wire [8:0] read_addr,output wire [7:0] read_data,
 output reg [8:0] write_addr=0,input wire [7:0] write_data,
 output wire pending,output reg [1:0] unit=0,output reg writing=0,
 output reg [31:0] lba=0,epoch=0,token=0,
 input wire [8:0] worker_read_addr,output wire [7:0] worker_read_data,
 input wire reply_valid,input wire [31:0] reply_token,input wire [7:0] reply_error,
 input wire data_valid,input wire [7:0] data_byte,input wire packet_end,packet_bad,
 output reg quarantined=0,output reg [31:0] completed=0,failed=0
);
 localparam IDLE=0,LOAD_WAIT=1,LOAD_BYTE=2,WAIT_REPLY=3,DATA=4;
 reg [2:0] state=IDLE;
 reg [31:0] sectors[0:2],generation[0:2];reg [2:0] writable=0;
 reg [31:0] timer=0;reg [9:0] count=0;reg overflow=0;
 (* ramstyle="M10K" *) reg [7:0] buffer[0:511];
 reg [7:0] buffer_q=0;
 assign read_data=buffer_q;assign worker_read_data=buffer_q;
 assign pending=reset_n && state==WAIT_REPLY && !quarantined;
 assign req_ready=reset_n && state==IDLE && !rsp_valid && !quarantined;
 task finish;
  input [3:0] code;
  begin state<=IDLE;rsp_valid<=1;rsp_error<=code;
   if(code==0)completed<=completed+1'b1;else failed<=failed+1'b1;
  end
 endtask
 always @(posedge clk)begin
  buffer_q<=buffer[writing?worker_read_addr:read_addr];
  if(state==LOAD_BYTE && reset_n)buffer[write_addr]<=write_data;
  else if(state==DATA && data_valid && count<512 && reset_n)buffer[count[8:0]]<=data_byte;
  if(!reset_n)begin
   sectors[0]<=0;sectors[1]<=0;generation[0]<=0;generation[1]<=0;sectors[2]<=0;generation[2]<=0;writable<=0;
   state<=IDLE;timer<=0;count<=0;overflow<=0;quarantined<=0;
   rsp_valid<=0;rsp_error<=0;write_addr<=0;unit<=0;writing<=0;
   lba<=0;epoch<=0;token<=0;completed<=0;failed<=0;
  end else begin
   if(rsp_valid && rsp_ready)rsp_valid<=0;
   if(mount_valid && mount_unit<3)begin
    sectors[mount_unit]<=mount_present?mount_sectors:0;
    generation[mount_unit]<=mount_epoch;writable[mount_unit]<=mount_present && mount_writable;
   end
   case(state)
    IDLE:if(req_valid && req_ready)begin
     unit<=req_unit;writing<=req_write;lba<=req_lba;epoch<=req_epoch;
     token<=token+1'b1;timer<=0;count<=0;overflow<=0;write_addr<=0;
     if(req_unit>=3)finish(8);
     else if(sectors[req_unit]==0)finish(1);
     else if(req_epoch!=generation[req_unit])finish(4);
     else if(req_lba>=sectors[req_unit])finish(2);
     else if(req_write && !writable[req_unit])finish(7);
     else state<=req_write?LOAD_WAIT:WAIT_REPLY;
    end
    LOAD_WAIT:state<=LOAD_BYTE;
    LOAD_BYTE:if(write_addr==511)state<=WAIT_REPLY;
      else begin write_addr<=write_addr+1'b1;state<=LOAD_WAIT;end
    WAIT_REPLY:if(reply_valid)begin
     if(reply_token!=token)begin finish(4);if(writing)quarantined<=1;end
     else if(reply_error!=0)finish(3);
     else if(writing)finish(0);
     else begin count<=0;overflow<=0;state<=DATA;end
    end
    DATA:begin
     if(data_valid)begin if(count<512)count<=count+1'b1;else overflow<=1;end
     // The last byte and packet_end may share one clock edge.
     if(packet_end)finish(!packet_bad && !overflow &&
       ((count==512 && !data_valid)||(count==511 && data_valid))?4'd0:4'd5);
    end
   endcase
   if(state!=IDLE)begin
    timer<=timer+1'b1;
    if(timer==TIMEOUT_CYCLES-1)begin
     finish(6);if(writing && state==WAIT_REPLY)quarantined<=1;
    end
   end
   if(mount_valid && ((state!=IDLE && mount_unit==unit) ||
      (state==IDLE && req_valid && req_ready && mount_unit==req_unit)))begin
    finish(4);// stale
   end
  end
 end
endmodule
