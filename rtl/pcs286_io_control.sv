// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
module pcs286_io_control #(parameter KEYBOARD_ENABLE=0,KBC_83_COMPAT=0,KBC_INDEPENDENT_INPUT=0,GUEST_SAFE=0,AUX_ENABLE=0)(
 input wire clk,reset,service_tick,req_valid,output wire req_ready,
 input wire req_write,req_word,req_debug,input wire [15:0] req_port,req_wdata,
 output wire rsp_valid,input wire rsp_ready,output wire [15:0] rsp_rdata,output wire [1:0] rsp_error,
 output wire a20,reset_level,irq1,irq12,keyboard_inhibited,aux_inhibited,
 output wire [7:0] ioc_selector,ioc_data,ioc_control,kbc_status,kbc_command,kbc_output,vendor_p2,
 input wire keyboard_rx_valid,input wire [7:0] keyboard_rx_data,output wire keyboard_rx_ready,
 output wire keyboard_tx_valid,output wire [7:0] keyboard_tx_data,input wire keyboard_tx_ready,
 input wire aux_rx_valid,input wire [7:0] aux_rx_data,output wire aux_rx_ready,
 output wire aux_tx_valid,output wire [7:0] aux_tx_data,input wire aux_tx_ready
);
 reg active=0;reg [1:0] target=0;
 // The IOC02 answers reads and writes of 68h and 6Ah and writes of 6Ch; the
 // 8042 answers 60h and 64h.
 wire [1:0] selected=(req_port==16'h68||req_port==16'h6a||(req_write&&req_port==16'h6c))?1:
                     (req_port==16'h60||req_port==16'h64)?2:0;
 wire i_ready,k_ready,k_valid;wire [15:0] k_data;wire [1:0] k_error;
 reg i_valid=0;reg [15:0] i_data=0;reg [1:0] i_error=0;
 assign req_ready=!reset&&!active&&(selected==1?i_ready:selected==2?k_ready:1'b1);
 assign rsp_valid=!reset&&active&&(target==1?i_valid:target==2?k_valid:1'b1);
 assign rsp_rdata=target==1?i_data:target==2?k_data:16'b0;
 assign rsp_error=target==1?i_error:target==2?k_error:2'd1;
 // Olivetti IOC02 (palim_ioc02 of palimOlivetti). Each accepted byte access
 // is one I/O cycle of the part: chip select, address bits 2-0 and one clock
 // of IOR or IOW. The part has no read side effect, so a debug read is a
 // plain read. A word access or a debug write answers error 2 and makes no
 // cycle; an access the part does not answer, error 1.
 // ioc_selector is the control register (68h); ioc_data and ioc_control are
 // the data latch (6Ah, as written). The 6Ch latch drives nothing on this
 // board.
 wire i_accept=req_valid&&!active&&selected==1&&i_ready;
 wire i_refused=req_word||(req_debug&&req_write);
 wire i_cycle=i_accept&&!i_refused;
 wire [7:0] ioc_d_out;wire ioc_d_oe,ioc_claim;
 palim_ioc02 ioc(.clk(clk),.reset(reset),.cs(i_cycle),.a(req_port[2:0]),.ior(i_cycle&&!req_write),.iow(i_cycle&&req_write),
  .d_in(req_wdata[7:0]),.d_out(ioc_d_out),.d_oe(ioc_d_oe),.claim(ioc_claim),
  .control(ioc_selector),.data(ioc_data),.reg_6c());
 assign ioc_control=ioc_data;
 assign i_ready=!reset&&(!i_valid||(active&&target==1&&rsp_ready));
 always @(posedge clk)begin
  if(reset)begin i_valid<=0;i_data<=0;i_error<=0;end
  else begin
   if(i_valid&&active&&target==1&&rsp_ready)i_valid<=0;
   if(i_accept)begin
    i_valid<=1;
    i_data<={8'b0,i_cycle&&ioc_d_oe?ioc_d_out:8'h00};
    i_error<=i_refused?2'd2:!ioc_claim?2'd1:2'd0;
   end
  end
 end
 pcs286_kbc_port #(.GUEST_SAFE(GUEST_SAFE),.KEYBOARD_ENABLE(KEYBOARD_ENABLE),.KBC_83_COMPAT(KBC_83_COMPAT),.INDEPENDENT_INPUT(KBC_INDEPENDENT_INPUT),.AUX_ENABLE(AUX_ENABLE)) kbc(.clk(clk),.reset(reset),.service_tick(service_tick),
  .req_valid(req_valid&&!active&&selected==2),.req_ready(k_ready),.req_write(req_write),
  .req_word(req_word),.req_debug(req_debug),.req_port(req_port),.req_wdata(req_wdata),
  .rsp_valid(k_valid),.rsp_ready(active&&target==2&&rsp_ready),.rsp_rdata(k_data),.rsp_error(k_error),
  .a20(a20),.reset_level(reset_level),.irq1(irq1),.irq12(irq12),.keyboard_inhibited(keyboard_inhibited),.aux_inhibited(aux_inhibited),
  .status_byte(kbc_status),.command_byte(kbc_command),.output_port(kbc_output),.vendor_p2(vendor_p2),
  .keyboard_rx_valid(keyboard_rx_valid),.keyboard_rx_data(keyboard_rx_data),.keyboard_rx_ready(keyboard_rx_ready),
  .keyboard_tx_valid(keyboard_tx_valid),.keyboard_tx_data(keyboard_tx_data),.keyboard_tx_ready(keyboard_tx_ready),
  .aux_rx_valid(aux_rx_valid),.aux_rx_data(aux_rx_data),.aux_rx_ready(aux_rx_ready),
  .aux_tx_valid(aux_tx_valid),.aux_tx_data(aux_tx_data),.aux_tx_ready(aux_tx_ready));
 always @(posedge clk)begin
  if(reset)begin active<=0;target<=0;end
  else begin
   if(req_valid&&req_ready)begin target<=selected;active<=1;end
   if(rsp_valid&&rsp_ready)active<=0;
  end
 end
endmodule
