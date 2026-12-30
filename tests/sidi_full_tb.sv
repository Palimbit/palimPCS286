// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The SiDi top on its pins, with a cycle SDRAM. Clocks and SPI come from sidi_full_host.cpp.
`timescale 1ns/1ps
module sidi_full_tb #(parameter ADLIB=0,SOUND_BLASTER=0,CDROM=0,EMS=0,DRIVE_SOUND=0,SERIAL_LOOP=0)(input wire clk,cpu_clk,cpu_mark,video_clk,locked,sck,mosi,ss2,ss3,conf,output wire miso,output wire sel25,led,uart,speaker,right,output wire [7:0] dac_l,dac_r,
 output wire [5:0] vr,vg,vb,output wire hs,vs,
 output reg io_ev=0,io_w=0,io_wd=0,output reg [15:0] io_p=0,io_d=0,output reg dma_ev=0,output reg dma_wd=0,output reg [23:0] dma_a=0,output reg [15:0] dma_d=0,
 output wire run,failed,cpu_failed,initialized,output wire [23:0] pc);
 wire spi_do;assign miso=spi_do;
 wire [12:0] a;wire [1:0] bank;wire cs,ras,cas,we,cke,dqml,dqmh;wire [15:0] dq;
 pcs286_sidi_top #(.ADLIB(ADLIB),.SOUND_BLASTER(SOUND_BLASTER),.CDROM(CDROM),.EMS(EMS),.DRIVE_SOUND(DRIVE_SOUND)) top(.CLOCK_27(1'b0),.SPI_SCK(sck),.SPI_DI(mosi),.SPI_SS2(ss2),.SPI_SS3(ss3),.CONF_DATA0(conf),.UART_RXD(SERIAL_LOOP!=0?uart:1'b1),.UART_TXD(uart),.SPI_DO(spi_do),
  .SDRAM_A(a),.SDRAM_BA(bank),.SDRAM_nCS(cs),.SDRAM_nRAS(ras),.SDRAM_nCAS(cas),.SDRAM_nWE(we),.SDRAM_CKE(cke),.SDRAM_CLK(),.SDRAM_DQML(dqml),.SDRAM_DQMH(dqmh),
  .SDRAM_DQ(dq),.VGA_R(vr),.VGA_G(vg),.VGA_B(vb),.VGA_HS(hs),.VGA_VS(vs),.LED(led),.AUDIO_L(speaker),.AUDIO_R(right));
 // What the Sound Blaster's two DAC channels take.
 generate if(SOUND_BLASTER!=0)begin:sb assign dac_l=top.machine.sound.card.card_slot.dac_left,dac_r=top.machine.sound.card.card_slot.dac_right;end
 else begin:no_sb assign dac_l=8'h80,dac_r=8'h80;end endgenerate
 // The sounds of the drives: what moved, and the samples that were not zero.
 generate if(DRIVE_SOUND!=0)begin:heard
  integer steps=0,seeks=0,motor=0,samples=0,loudest=0;
  wire signed [10:0] pcm=top.machine.drive_pcm;
  always @(posedge clk)begin
   steps<=steps+32'(top.machine.drive_step);seeks<=seeks+32'(top.machine.drive_sound.seek);
   if(top.machine.drive_sound.player.tick)begin
    motor<=motor+32'(top.machine.drive_motor);samples<=samples+32'(pcm!=0);
    if(32'(pcm)>loudest)loudest<=32'(pcm);
   end
  end
  final $display("drive sounds: %0d steps, %0d seeks, motor on %0d samples, %0d samples not zero, highest %0d",steps,seeks,motor,samples,loudest);
 end endgenerate
 assign sel25=top.clocks.select_25;
 assign run=top.run;assign failed=top.storage_failed;assign cpu_failed=top.machine_failed;assign initialized=top.initialized;
 // CAS 2, bursts of eight, single writes; the pin clock is half a period late.
 reg [15:0] mem[0:16777215]/*verilator public*/;reg [12:0] row[0:3];reg [23:0] at=0;reg [3:0] left=0;reg first=0,drive=0;reg [15:0] q=0;
 assign dq=drive?q:16'hzzzz;
 always @(negedge clk)begin
  first<=0;drive<=0;
  if(first||left!=0)begin q<=mem[at];drive<=1;at[2:0]<=at[2:0]+3'd1;left<=first?4'd7:left-4'd1;end
  if(!cs)case({ras,cas,we})
   3'b011:row[bank]<=a;
   3'b101:begin first<=1;at<={bank,row[bank],a[8:0]};end
   3'b100:begin if(!dqml)mem[{bank,row[bank],a[8:0]}][7:0]<=dq[7:0];if(!dqmh)mem[{bank,row[bank],a[8:0]}][15:8]<=dq[15:8];end
   default:begin end
  endcase
 end
 reg w=0,wd=0;reg [15:0] p=0,d=0;
 always @(posedge clk)begin
  if(top.machine.system.control_valid&&top.machine.system.control_ready)begin w<=top.machine.system.control_write;wd<=top.machine.system.control_word;p<=top.machine.system.control_port;d<=top.machine.system.control_wdata;end
  io_ev<=top.machine.system.control_rsp_valid&&top.machine.system.control_rsp_ready;io_w<=w;io_wd<=wd;io_p<=p;io_d<=w?d:top.machine.system.control_rdata;
  dma_ev<=top.machine.system.dma_valid&&top.machine.system.dma_ready&&top.machine.system.dma_write;dma_wd<=top.machine.system.dma_word;
  dma_a<=top.machine.system.dma_address[23:0];dma_d<=top.machine.system.dma_wdata;
 end
 assign pc=top.machine.system.csbase+{8'b0,top.machine.system.ip};
endmodule
module pcs286_sidi_clocks(input wire clock_27,select_25,output wire clk,cpu_clk,
`ifdef PCS286_SIDI_CPU_16
 output wire cpu_mark,
`endif
 output wire sdram_clk,video_clk,locked);
`ifdef PCS286_SIDI_CPU_16
 assign cpu_mark=sidi_full_tb.cpu_mark;
`endif
 assign clk=sidi_full_tb.clk;assign cpu_clk=sidi_full_tb.cpu_clk;assign video_clk=sidi_full_tb.video_clk;assign sdram_clk=!sidi_full_tb.clk;assign locked=sidi_full_tb.locked;
endmodule
module altclkctrl #(parameter clock_type="",intended_device_family="")(input wire [3:0] inclk,input wire [1:0] clkselect,input wire ena,output wire outclk);assign outclk=inclk[0];endmodule
