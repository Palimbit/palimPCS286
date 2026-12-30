// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// A=0, B=1, HD=2. Round-robin ownership lasts through response deassertion.
module pcs86_sector_rw_arbiter3(
 input wire clk,reset_n,
 input wire [2:0] s_req_valid,s_req_write,input wire [95:0] s_req_lba,s_req_epoch,
 output wire [2:0] s_req_ready,s_rsp_valid,output wire [11:0] s_rsp_error,
 input wire [2:0] s_rsp_ready,input wire [26:0] s_read_addr,output wire [23:0] s_read_data,
 output wire m_req_valid,output wire [1:0] m_req_unit,output wire m_req_write,
 output wire [31:0] m_req_lba,m_req_epoch,input wire m_req_ready,m_rsp_valid,
 input wire [3:0] m_rsp_error,output wire m_rsp_ready,
 output wire [8:0] m_read_addr,input wire [7:0] m_read_data,
 input wire [8:0] m_write_addr,output wire [7:0] m_write_data,
 output wire [26:0] s_write_addr,input wire [23:0] s_write_data
);
 localparam IDLE=0,SEND=1,REPLY=2,RELEASE=3;
 reg [1:0] state=IDLE,owner=0,prefer=0;
 reg writing=0;reg [31:0] address=0,epoch=0;
 wire [1:0] winner=prefer==0?(s_req_valid[0]?2'd0:s_req_valid[1]?2'd1:2'd2):
                         prefer==1?(s_req_valid[1]?2'd1:s_req_valid[2]?2'd2:2'd0):
                                   (s_req_valid[2]?2'd2:s_req_valid[0]?2'd0:2'd1);
 assign m_req_valid=reset_n && state==SEND;
 assign m_req_unit=owner;assign m_req_write=writing;
 assign m_req_lba=address;assign m_req_epoch=epoch;
 assign s_req_ready=reset_n && state==SEND && m_req_ready?(3'b001<<owner):3'b000;
 assign s_rsp_valid=reset_n && state==REPLY && m_rsp_valid?(3'b001<<owner):3'b000;
 assign m_rsp_ready=reset_n && state==REPLY && s_rsp_ready[owner];
 assign m_read_addr=s_read_addr[9*owner+:9];
 assign m_write_data=s_write_data[8*owner+:8];
 assign s_write_addr={m_write_addr,m_write_addr,m_write_addr};
 genvar n;
 generate for(n=0;n<3;n=n+1)begin:route
  assign s_rsp_error[4*n+:4]=owner==n?m_rsp_error:4'b0;
  assign s_read_data[8*n+:8]=owner==n?m_read_data:8'b0;
 end endgenerate
 always @(posedge clk)begin
  if(!reset_n)begin state<=IDLE;owner<=0;prefer<=0;address<=0;epoch<=0;writing<=0;end
  else case(state)
   IDLE:if(|s_req_valid)begin
    owner<=winner;address<=s_req_lba[32*winner+:32];epoch<=s_req_epoch[32*winner+:32];
    writing<=s_req_write[winner];state<=SEND;
   end
   SEND:if(m_req_ready)begin prefer<=owner==2?2'd0:owner+2'd1;state<=REPLY;end
   REPLY:if(m_rsp_valid && m_rsp_ready)state<=RELEASE;
   RELEASE:if(!m_rsp_valid)state<=IDLE;
  endcase
 end
endmodule
