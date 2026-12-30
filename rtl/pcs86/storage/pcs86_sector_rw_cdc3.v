// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Two-clock sector mailbox. Full write upload precedes request publication.
// Client-only reset drops delivery; dispatched operations are drained and may
// still program the medium. Common reset must cancel manager/worker together.
module pcs86_sector_rw_cdc3 #(parameter UNIT=0,UPLOAD_TIMEOUT_CYCLES=50000000)(
 input wire reset_n,client_clk,service_clk,client_reset_n,
 input wire s_req_valid,s_req_write,input wire [31:0] s_req_lba,s_req_epoch,
 output wire s_req_ready,input wire s_write_valid,input wire [8:0] s_write_index,
 input wire [7:0] s_write_data,output wire s_write_ready,
 output reg s_rsp_valid=0,output reg [3:0] s_rsp_error=0,input wire s_rsp_ready,
 input wire [8:0] s_read_addr,output reg [7:0] s_read_data=0,
 output reg s_mount_valid=0,s_mount_present=0,s_mount_writable=0,
 output reg [31:0] s_mount_sectors=0,s_mount_epoch=0,
 output wire m_req_valid,m_req_write,output wire [31:0] m_req_lba,m_req_epoch,
 input wire m_req_ready,m_rsp_valid,input wire [3:0] m_rsp_error,
 output wire m_rsp_ready,output reg [8:0] m_read_addr=0,input wire [7:0] m_read_data,
 input wire [8:0] m_write_addr,output reg [7:0] m_write_data=0,
 input wire mount_valid,input wire [1:0] mount_unit,input wire mount_present,mount_writable,
 input wire [31:0] mount_sectors,mount_epoch
);
 // Intentional true dual-port RAM. Waive only its declaration; all other
 // MULTIDRIVEN diagnostics remain fatal in the integration tests.
 /* verilator lint_off MULTIDRIVEN */
 (* ramstyle="M10K, no_rw_check" *) reg [7:0] buffer[0:511];
 /* verilator lint_on MULTIDRIVEN */
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] client_release=0,service_release=0;
 always @(posedge client_clk or negedge reset_n)
  if(!reset_n)client_release<=0;else client_release<={client_release[0],1'b1};
 always @(posedge service_clk or negedge reset_n)
  if(!reset_n)service_release<=0;else service_release<={service_release[0],1'b1};
 localparam C_IDLE=0,C_FILL=1,C_WAIT=2,C_RESP=3;
 reg [1:0] client_state=C_IDLE;
 reg [8:0] upload_index=0;reg [31:0] upload_timer=0;
 reg dispatched=0,aborted=0;
 reg request_toggle=0,response_toggle=0,ack_toggle=0,request_seen=0;
 (* preserve,dont_merge *)reg [64:0] request_hold=0,request_capture=0;
 (* preserve,dont_merge *)reg [3:0] response_hold=0;
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] request_sync=0,response_sync=0,ack_sync=0,service_up_sync=0;
 localparam M_IDLE=0,M_SEND=1,M_REPLY=2,M_WAIT_BYTE=3,M_COPY_BYTE=4,M_PUBLISH=5,M_ACK=6;
 reg [2:0] state=M_IDLE;
 assign s_req_ready=client_release[1] && service_up_sync[1] && client_reset_n && client_state==C_IDLE;
 assign s_write_ready=client_release[1] && client_reset_n && client_state==C_FILL;
 assign m_req_valid=service_release[1] && state==M_SEND;
 assign {m_req_write,m_req_lba,m_req_epoch}=request_capture;
 assign m_rsp_ready=service_release[1] && state==M_PUBLISH;
 // True dual-port storage. No reset loop. Each port uses its own clock.
 wire [8:0] client_buffer_addr=client_state==C_FILL?upload_index:s_read_addr;
 always @(posedge client_clk)begin
  s_read_data<=buffer[client_buffer_addr];
  if(s_write_valid && s_write_ready && s_write_index==upload_index)
   buffer[client_buffer_addr]<=s_write_data;
 end
 wire [8:0] service_buffer_addr=state==M_COPY_BYTE?m_read_addr:m_write_addr;
 always @(posedge service_clk)begin
  m_write_data<=buffer[service_buffer_addr];
  if(service_release[1] && state==M_COPY_BYTE)buffer[service_buffer_addr]<=m_read_data;
 end
 always @(posedge client_clk or negedge client_release[1])begin
  if(!client_release[1])begin
   client_state<=C_IDLE;upload_index<=0;upload_timer<=0;dispatched<=0;aborted<=0;
   request_toggle<=0;ack_toggle<=0;request_hold<=0;
   response_sync<=0;service_up_sync<=0;s_rsp_valid<=0;s_rsp_error<=0;
  end else begin
   response_sync<={response_sync[0],response_toggle};
   service_up_sync<={service_up_sync[0],service_release[1]};
   if(client_state==C_WAIT && !client_reset_n)aborted<=1;
   case(client_state)
    C_IDLE:if(s_req_valid && s_req_ready)begin
     request_hold<={s_req_write,s_req_lba,s_req_epoch};aborted<=0;
     upload_index<=0;upload_timer<=0;dispatched<=!s_req_write;
     if(s_req_write)client_state<=C_FILL;
     else begin request_toggle<=!request_toggle;client_state<=C_WAIT;end
    end
    C_FILL:begin
     upload_timer<=upload_timer+1'b1;
     if(!client_reset_n)client_state<=C_IDLE;
     else if(s_write_valid && s_write_ready)begin
      if(s_write_index!=upload_index)begin s_rsp_valid<=1;s_rsp_error<=8;client_state<=C_RESP;end
      else if(upload_index==511)begin
       request_toggle<=!request_toggle;dispatched<=1;client_state<=C_WAIT;
      end else upload_index<=upload_index+1'b1;
     end else if(upload_timer==UPLOAD_TIMEOUT_CYCLES-1)begin
      s_rsp_valid<=1;s_rsp_error<=6;client_state<=C_RESP;
     end
    end
    C_WAIT:if(response_sync[1]==request_toggle)begin
     if(aborted || !client_reset_n)begin ack_toggle<=request_toggle;client_state<=C_IDLE;end
     else begin s_rsp_valid<=1;s_rsp_error<=response_hold;client_state<=C_RESP;end
    end
    C_RESP:if(s_rsp_ready || !client_reset_n)begin
     s_rsp_valid<=0;client_state<=C_IDLE;if(dispatched)ack_toggle<=request_toggle;
    end
   endcase
  end
 end
 always @(posedge service_clk or negedge service_release[1])begin
  if(!service_release[1])begin
   request_sync<=0;ack_sync<=0;request_seen<=0;response_toggle<=0;
   request_capture<=0;response_hold<=0;m_read_addr<=0;state<=M_IDLE;
  end else begin
   request_sync<={request_sync[0],request_toggle};ack_sync<={ack_sync[0],ack_toggle};
   case(state)
    M_IDLE:if(request_sync[1]!=request_seen)begin
     request_capture<=request_hold;request_seen<=request_sync[1];state<=M_SEND;
    end
    M_SEND:if(m_req_valid && m_req_ready)begin
     if(m_rsp_valid)begin
      response_hold<=m_rsp_error;m_read_addr<=0;
      state<=m_rsp_error==0 && !m_req_write?M_WAIT_BYTE:M_PUBLISH;
     end else state<=M_REPLY;
    end
    M_REPLY:if(m_rsp_valid)begin
     response_hold<=m_rsp_error;m_read_addr<=0;
     state<=m_rsp_error==0 && !m_req_write?M_WAIT_BYTE:M_PUBLISH;
    end
    M_WAIT_BYTE:state<=M_COPY_BYTE;
    M_COPY_BYTE:if(m_read_addr==511)state<=M_PUBLISH;
     else begin m_read_addr<=m_read_addr+1'b1;state<=M_WAIT_BYTE;end
    M_PUBLISH:begin response_toggle<=request_seen;state<=M_ACK;end
    M_ACK:if(ack_sync[1]==request_seen)state<=M_IDLE;
   endcase
   if(mount_valid && mount_unit==UNIT && (state==M_WAIT_BYTE || state==M_COPY_BYTE))begin
    response_hold<=4;state<=M_PUBLISH;
   end
  end
 end
`ifdef VERILATOR
 // Observer-only protocol assertions. Different ports must never fill the
 // packet simultaneously; publication/acknowledgement owns the whole buffer.
 always @(posedge client_clk)if(client_release[1] && s_write_valid && s_write_ready && service_release[1] && state==M_COPY_BYTE)
  $fatal(1,"MiSTer packet RAM ownership collision");
 always @(posedge service_clk)if(service_release[1] && state==M_COPY_BYTE && client_release[1] && client_state==C_FILL)
  $fatal(1,"MiSTer packet RAM simultaneous upload/read-copy");
`endif
 // Coalescing mount snapshot, generation and permission included.
 reg mount_toggle=0,mount_ack=0,mount_seen=0,mount_busy=0,mount_dirty=1;
 (* preserve,dont_merge *)reg [65:0] mount_latest=0,mount_hold=0;
 (* preserve,dont_merge,altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] mount_sync=0,mount_ack_sync=0;
 reg client_was_up=0;
 always @(posedge service_clk or negedge service_release[1])begin
  if(!service_release[1])begin
   mount_toggle<=0;mount_busy<=0;mount_dirty<=1;mount_latest<=0;mount_hold<=0;mount_ack_sync<=0;
  end else begin
   mount_ack_sync<={mount_ack_sync[0],mount_ack};
   if(mount_busy && mount_ack_sync[1]==mount_toggle)mount_busy<=0;
   if(!mount_busy && mount_dirty)begin
    mount_hold<=mount_latest;mount_toggle<=!mount_toggle;mount_busy<=1;mount_dirty<=0;
   end
   if(mount_valid && mount_unit==UNIT)begin
    mount_latest<={mount_present,mount_writable,mount_sectors,mount_epoch};mount_dirty<=1;
   end
  end
 end
 always @(posedge client_clk or negedge client_release[1])begin
  if(!client_release[1])begin
   mount_sync<=0;mount_ack<=0;mount_seen<=0;s_mount_valid<=0;
   s_mount_present<=0;s_mount_writable<=0;s_mount_sectors<=0;s_mount_epoch<=0;client_was_up<=0;
  end else begin
   mount_sync<={mount_sync[0],mount_toggle};s_mount_valid<=0;client_was_up<=client_reset_n;
   if(client_reset_n && !client_was_up)s_mount_valid<=1;
   if(mount_sync[1]!=mount_seen)begin
    {s_mount_present,s_mount_writable,s_mount_sectors,s_mount_epoch}<=mount_hold;
    s_mount_valid<=client_reset_n;mount_seen<=mount_sync[1];mount_ack<=mount_sync[1];
   end
  end
 end
endmodule
