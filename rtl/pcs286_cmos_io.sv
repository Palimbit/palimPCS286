// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Battery-file front end, not CPU state.
`timescale 1ns/1ps
module pcs286_cmos_io #(parameter integer QUIET_CYCLES=24000000,GUEST_SAFE=0)(
 input wire clk,reset,rtc_tick,
 input wire req_valid,req_write,req_word,req_debug,input wire [15:0] req_port,req_wdata,
 output wire req_ready,output reg rsp_valid=0,input wire rsp_ready,
 output reg [15:0] rsp_rdata=0,output reg [1:0] rsp_error=0,
 input wire uio_start,uio_stop,uio_abort,uio_valid,input wire [7:0] uio_rx,output wire [7:0] uio_tx,
 output reg boot_done=0,output wire irq8,nmi_mask,calendar_error,output reg save_error=0
);
 localparam IDLE=0,SA=1,RA=2,SB=3,RB=4,FREEZE=5,SS=6,RS=7,
  FB=8,WB=9,CURSOR=10,ABORT_CURSOR=11,LB=12,SETB=13,LS=14,LW=15,
  LFB=16,LWB=17,LD=18,RD=19,LC=20,ES=21,ER=22;
 reg [4:0] state=IDLE;reg [6:0] guest_index=0,cursor=0;
 reg guest_mask=1,dirty=0,snapshot_valid=0,snapshot_fetched=0,capture_pending=0,load_pending=0;
 reg [7:0] saved_b=0,first_second=0;reg held_irq=0;
 reg [31:0] version=0,snapshot_version=0,token=0;
 localparam QW=$clog2(QUIET_CYCLES+1)>0?$clog2(QUIET_CYCLES+1):1;
 reg [QW-1:0] quiet=0;
 reg frame=0,bad_load=0;reg [7:0] command=0,count=0,result_byte=0;
 reg [31:0] frame_token=0;
 wire idle=state==IDLE;
 wire accept=req_valid&&req_ready;
 wire byte_ok=!req_word&&!(req_debug&&req_write)&&(req_port==16'h70||req_port==16'h71);
 assign req_ready=!reset&&boot_done&&idle&&!capture_pending&&!load_pending&&(!rsp_valid||rsp_ready);
 wire dirty_ready=boot_done&&dirty&&quiet==QUIET_CYCLES&&!snapshot_valid;
 wire token_ok=frame_token==token;
 wire nv_command=command>=8'he8&&command<=8'hec;
 wire restore_byte=uio_valid&&frame&&command==8'heb&&count>=5&&count<=132&&token_ok&&!boot_done&&idle&&!load_pending;
 wire [6:0] spi_index=7'(count-8'd5);
 wire [7:0] rtc_data;wire [1:0] rtc_error;
 wire [7:0] snapshot_data;wire snapshot_write=state==RS;
 wire [6:0] ram_read_addr=(state==LB||state==SETB)?7'd11:!idle?cursor:spi_index;
 wire [7:0] captured=cursor==12||cursor==13?8'b0:cursor==11?saved_b:cursor==10?rtc_data&8'h7f:rtc_data;
 pcs286_cmos_ram image(.clk(clk),.write_enable(restore_byte||snapshot_write),
  .write_address(restore_byte?spi_index:cursor),.write_data(restore_byte?uio_rx:captured),.read_address(ram_read_addr),.read_data(snapshot_data));
 assign uio_tx=command==8'he8 ? (count==1?{1'b1,2'b0,save_error,!idle,snapshot_valid,dirty_ready,boot_done}:
  count>=2&&count<=5?8'(token>>(8*(int'(count)-2))):8'b0):
  command==8'hea&&count>=5&&count<=132&&token_ok&&snapshot_valid?snapshot_data:8'b0;
 wire rtc_irq;assign irq8=idle?rtc_irq:held_irq;
 reg rtc_access,rtc_write,rtc_debug;reg [15:0] rtc_port;reg [7:0] rtc_wdata;
 pcs286_rtc_ports rtc(.clk(clk),.reset(reset),.tick(rtc_tick),.access(rtc_access),.writing(rtc_write),.debug_access(rtc_debug),
  .port(rtc_port),.wdata(rtc_wdata),.rdata(rtc_data),.error(rtc_error),.irq8(rtc_irq),.nmi_mask(nmi_mask));
 // The DS1287 has no calendar error state.
 assign calendar_error=0;
 // The HT101A NMI mask beside the RTC it shares port 70h with: every write the
 // RTC accepts at 70h, the guest's and this front end's own, sets it. The
 // other HT101A functions of palim_ht101a_misc are in pcs286_at_devices.
 palim_ht101a_nmi_mask nmi(.clk(clk),.reset(reset),.write(rtc_access&&rtc_write&&rtc_port==16'h70&&rtc_error==0),
  .wdata(rtc_wdata[7]),.mask(nmi_mask));
 always @*begin
  rtc_access=0;rtc_write=0;rtc_debug=0;rtc_port=16'h71;rtc_wdata=0;
  if(idle)begin
   rtc_access=accept&&byte_ok&&!(req_port==16'h70&&!req_write&&!req_debug);
   rtc_write=req_write;rtc_debug=req_debug;rtc_port=req_port;rtc_wdata=req_wdata[7:0];
  end else case(state)
   SA,SB,SS,FB,CURSOR,ABORT_CURSOR,LB,LS,LFB,LD,LC,ES:begin
    rtc_access=1;rtc_write=1;rtc_port=16'h70;
    rtc_wdata={guest_mask,(state==SA||state==FB)?7'd10:(state==SB||state==LB||state==LFB)?7'd11:
     state==LD?7'd13:state==ES?7'd0:(state==CURSOR||state==ABORT_CURSOR||state==LC)?guest_index:cursor};
   end
   RA,RB,RS,WB,ER:begin rtc_access=1;rtc_debug=1;end
   LWB:begin rtc_access=1;rtc_write=1;rtc_wdata=saved_b;end
   SETB:begin rtc_access=1;rtc_write=1;rtc_wdata=snapshot_data|8'h80;end
   // The module holds 64 bytes, seen twice in the 128-byte file: only the
   // first half is written back.
   LW:begin rtc_access=!cursor[6]&&cursor!=11&&cursor!=12&&cursor!=13;rtc_write=1;rtc_wdata=snapshot_data;end
   RD:rtc_access=1;
   default:begin end
  endcase
 end
 initial if(QUIET_CYCLES<1)$fatal(1,"CMOS debounce range");
 always @(posedge clk)begin
  if(reset)begin
   state<=IDLE;guest_index<=0;guest_mask<=1;dirty<=0;snapshot_valid<=0;snapshot_fetched<=0;capture_pending<=0;load_pending<=0;
   saved_b<=0;first_second<=0;held_irq<=0;version<=0;snapshot_version<=0;token<=0;quiet<=0;cursor<=0;
   frame<=0;bad_load<=0;command<=0;count<=0;result_byte<=0;frame_token<=0;
   boot_done<=0;save_error<=0;rsp_valid<=0;rsp_rdata<=0;rsp_error<=0;
  end else begin
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   if(dirty&&quiet<QUIET_CYCLES)quiet<=quiet+1'b1;
   if(uio_start)begin frame<=1;command<=0;count<=0;frame_token<=0;result_byte<=0;bad_load<=0;end
   if(frame&&uio_valid)begin
    if(count!=255)count<=count+1'b1;else if(nv_command)begin bad_load<=1;save_error<=1;end
    if(count==0)begin command<=uio_rx;if(uio_rx==8'hea)snapshot_fetched<=0;end
    else begin
     if(count<=4)frame_token[(count-1)*8+:8]<=uio_rx;
     if(command==8'hec&&count==5)result_byte<=uio_rx;
     if(restore_byte&&((spi_index==12||spi_index==13)&&uio_rx!=0||spi_index==10&&uio_rx[7]))bad_load<=1;
    end
   end
   if(uio_abort&&frame)begin frame<=0;if(nv_command)begin bad_load<=1;save_error<=1;end end
   if(uio_stop&&frame)begin
    frame<=0;
    case(command)
     8'he8:begin end
     8'he9:if(count==1&&dirty_ready)capture_pending<=1;
     8'hea:if(count!=133||!token_ok||!snapshot_valid)save_error<=1;else snapshot_fetched<=1;
     8'heb:if(count==133&&token_ok&&!boot_done&&idle&&!bad_load)load_pending<=1;else save_error<=1;
     8'hec:begin
      if(count==6&&token_ok&&idle)begin
       if(!boot_done&&result_byte==2)begin boot_done<=1;token<=token+1'b1;end
       else if(boot_done&&snapshot_valid&&(result_byte!=0||snapshot_fetched))begin
        snapshot_valid<=0;
        if(result_byte==0)begin if(version==snapshot_version)dirty<=0;save_error<=0;end
        else save_error<=1;
       end else save_error<=1;
      end else save_error<=1;
     end
     default:begin end
    endcase
   end
   case(state)
    IDLE:if(!rsp_valid||rsp_ready)begin
     if(load_pending)begin load_pending<=0;held_irq<=rtc_irq;state<=LB;end
     else if(capture_pending)begin capture_pending<=0;
      if(dirty_ready)begin held_irq<=rtc_irq;state<=SA;end
     end
    end
    SA:state<=RA;
    RA:if(rtc_data[7])state<=ABORT_CURSOR;else state<=SB;
    SB:state<=RB;
    RB:begin saved_b<=rtc_data;snapshot_version<=version;token<=token+1'b1;state<=FREEZE;end
    FREEZE:begin cursor<=0;state<=SS;end
    SS:state<=RS;
    RS:begin
     if(cursor==0)first_second<=rtc_data;
     if(cursor==127)state<=FB;else begin cursor<=cursor+1'b1;state<=SS;end
    end
    FB:state<=WB;
    WB:state<=rtc_data[7]?ABORT_CURSOR:ES;
    ES:state<=ER;
    ER:state<=rtc_data==first_second?CURSOR:ABORT_CURSOR;
    CURSOR:begin state<=IDLE;snapshot_valid<=1;end
    ABORT_CURSOR:state<=IDLE;
    LB:state<=SETB;
    SETB:begin saved_b<=snapshot_data;cursor<=0;state<=LS;end
    LS:state<=LW;
    LW:if(cursor==127)state<=LFB;else begin cursor<=cursor+1'b1;state<=LS;end
    LFB:state<=LWB;
    LWB:state<=LD;
    LD:state<=RD;
    RD:state<=LC;
    LC:begin state<=IDLE;boot_done<=1;dirty<=0;snapshot_valid<=0;token<=token+1'b1;end
    default:state<=IDLE;
   endcase
   // A guest write on the same edge as a save acknowledgement wins: no
   // configuration update may disappear behind an older durable snapshot.
   if(accept)begin
    rsp_valid<=1;rsp_rdata<=0;rsp_error<=0;
    if(req_port!=16'h70&&req_port!=16'h71)rsp_error<=1;
    else if(!byte_ok)rsp_error<=2;
    else begin
     if(req_port==16'h70&&!req_write&&!req_debug)rsp_rdata<=16'hff;
     else begin rsp_rdata<={8'b0,rtc_data};rsp_error<=rtc_error;end
     if(req_write&&rtc_error==0)begin
      if(req_port==16'h70)begin guest_index<=req_wdata[6:0];guest_mask<=req_wdata[7];end
      else if(guest_index!=12&&guest_index!=13)begin version<=version+1'b1;dirty<=1;quiet<=0;end
     end
    end
   end
  end
 end
endmodule
module pcs286_cmos_ram(input wire clk,write_enable,input wire [6:0] write_address,read_address,
 input wire [7:0] write_data,output reg [7:0] read_data);
 reg [7:0] bytes[0:127];
 always @(posedge clk)begin if(write_enable)bytes[write_address]<=write_data;read_data<=bytes[read_address];end
endmodule
