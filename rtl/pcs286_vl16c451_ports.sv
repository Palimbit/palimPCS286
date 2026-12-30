// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit)
// Serial and parallel ports of the PCS 286 board: the VL16C451
// (palim_vl16c451 of palimPCPeripherals), one 16C450-class UART and one
// printer port, with the 1.8432 MHz oscillator on XTAL1. See
// docs/vl16c451-integration.md. No timescale, as palim_vl16c451.
// - I/O: one byte access per access pulse. The board decodes CSA~ at
//   3F8h-3FFh (A2-A0 = the UART register) and CSP~ at 378h-37Ah (A1-A0 = the
//   printer register); printer selects CSP~. A read strobe of one clock puts
//   the register on the bus and has the read's side effects once; a write
//   acts when IOW~ rises, one clock later. done carries the byte.
// - INTS drives IRQ4 while MCR bit 3 enables it; INTP~ drives IRQ7 while
//   control register bit 4 enables it, active when low. An IRQ line the chip
//   does not drive is low.
// - XTAL1 is a phase accumulator on clk: XTAL_HZ on average, each period
//   the floor or the ceiling of CLOCK_HZ/XTAL_HZ clocks (26 or 27 at 48 MHz).
// - The connector inputs are asynchronous: two flip-flops each. The four
//   printer control lines are open drain: a line is low when the chip or the
//   outside pulls it low, and the chip reads that level.
module pcs286_vl16c451_ports #(
 // Frequency of clk: the PCS286 system clock, 48 MHz on MiSTer and EP55.
 parameter integer CLOCK_HZ=48_000_000,
 // The oscillator on XTAL1 (the baud table of the data sheet, p.2-12).
 parameter integer XTAL_HZ=1_843_200,
 // Board straps, not read from a schematic: BIDEN (pin 1) and ENIRQ~ (pin
 // 43) low. Pin 1 is LPTOE and pin 43 ground on the pin-compatible TL16C451,
 // where LPTOE low drives PD7-PD0.
 parameter integer BIDEN=0,
 parameter integer ENIRQ_N=0
)(
 input wire clk,reset,
 input wire access,writing,printer,input wire [2:0] address,input wire [7:0] wdata,
 output wire idle,output reg done,output reg [7:0] rdata,
 output wire irq4,irq7,
 // Serial connector, line levels: sin and sout 1 = mark; the modem lines
 // active low.
 input wire sin,cts_n,dsr_n,cd_n,ri_n,
 output wire sout,rts_n,dtr_n,
 // Printer connector: PD7-PD0 as the chip drives them while pd_oe, and their
 // level from outside (read in input mode); the control lines as they are
 // on the connector and what the outside does to them (0 = pulls low); the
 // status lines.
 output wire [7:0] pd_out,output wire pd_oe,input wire [7:0] pd_ext,
 output wire strobe_n,autofdxt_n,init_n,slctin_n,
 input wire strobe_n_ext,autofdxt_n_ext,init_n_ext,slctin_n_ext,
 input wire busy,ack_n,pe,slct,error_n
);
 // ---- XTAL1.
 function automatic integer gcd(input integer a,input integer b);
  integer x,y,t,i;
  begin
   x=a;y=b;
   for(i=0;i<48;i=i+1)if(y!=0)begin t=x%y;x=y;y=t;end
   gcd=x;
  end
 endfunction
 localparam integer G=gcd(CLOCK_HZ,XTAL_HZ);
 localparam integer STEP=XTAL_HZ/G,MODULUS=CLOCK_HZ/G;
 localparam integer W=$clog2(MODULUS+STEP)+1;
 reg [W-1:0] phase;reg xtal1_tick;
 wire [W-1:0] phase_next=phase+W'(STEP);
 always @(posedge clk)begin
  if(reset)begin phase<=0;xtal1_tick<=0;end
  else if(phase_next>=W'(MODULUS))begin phase<=phase_next-W'(MODULUS);xtal1_tick<=1;end
  else begin phase<=phase_next;xtal1_tick<=0;end
 end

 // ---- Connector inputs.
 localparam integer N=22;
 localparam [N-1:0] IDLE_LEVELS={1'b1,4'b1111,8'hff,1'b0,1'b1,1'b0,1'b1,1'b1,4'b1111};
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [N-1:0] meta,levels;
 always @(posedge clk)begin
  if(reset)begin meta<=IDLE_LEVELS;levels<=IDLE_LEVELS;end
  else begin meta<={sin,cts_n,dsr_n,cd_n,ri_n,pd_ext,busy,ack_n,pe,slct,error_n,strobe_n_ext,autofdxt_n_ext,init_n_ext,slctin_n_ext};levels<=meta;end
 end
 wire sin_s=levels[21],cts_s=levels[20],dsr_s=levels[19],cd_s=levels[18],ri_s=levels[17];
 wire [7:0] pd_ext_s=levels[16:9];
 wire busy_s=levels[8],ack_s=levels[7],pe_s=levels[6],slct_s=levels[5],error_s=levels[4];
 wire [3:0] control_ext_s=levels[3:0];

 // ---- Bus cycles.
 localparam [1:0] IO_IDLE=0,IO_STROBE=1,IO_RELEASE=2;
 reg [1:0] io_state;reg held_write,held_printer;reg [2:0] held_address;reg [7:0] held_data;
 wire strobe=io_state==IO_STROBE;
 wire [7:0] d_out;wire rdout;
 assign idle=io_state==IO_IDLE;
 always @(posedge clk)begin
  done<=0;
  if(reset)begin io_state<=IO_IDLE;held_write<=0;held_printer<=0;held_address<=0;held_data<=0;rdata<=0;end
  else case(io_state)
   IO_IDLE:if(access)begin held_write<=writing;held_printer<=printer;held_address<=address;held_data<=wdata;io_state<=IO_STROBE;end
   // Bits the chip does not drive read 1, as an open data bus does.
   IO_STROBE:begin rdata<=held_write ? 8'h00:rdout ? d_out:8'hff;io_state<=IO_RELEASE;end
   IO_RELEASE:begin done<=1;io_state<=IO_IDLE;end
   default:io_state<=IO_IDLE;
  endcase
 end

 // ---- The chip.
 wire ints,ints_oe,intp_n,intp_oe;
 wire strobe_n_out,autofdxt_n_out,init_n_out,slctin_n_out;
 assign {strobe_n,autofdxt_n,init_n,slctin_n}={strobe_n_out,autofdxt_n_out,init_n_out,slctin_n_out}&control_ext_s;
 // The levels on PD7-PD0: the chip's while it drives them, the outside's
 // otherwise.
 wire [7:0] pd_in=pd_oe ? pd_out:pd_ext_s;
 palim_vl16c451 chip(.clk(clk),.reset_n(!reset),
  .csa_n(!(strobe&&!held_printer)),.csp_n(!(strobe&&held_printer)),.a(held_address),
  .ior_n(!(strobe&&!held_write)),.iow_n(!(strobe&&held_write)),
  .d_in(held_data),.d_out(d_out),.rdout(rdout),
  .xtal1_tick(xtal1_tick),
  .sin(sin_s),.sout(sout),.cts_n(cts_s),.dsr_n(dsr_s),.cd_n(cd_s),.ri_n(ri_s),.rts_n(rts_n),.dtr_n(dtr_n),
  .ints(ints),.ints_oe(ints_oe),
  .biden(BIDEN!=0),.enirq_n(ENIRQ_N!=0),
  .pd_in(pd_in),.pd_out(pd_out),.pd_oe(pd_oe),
  .strobe_n_out(strobe_n_out),.autofdxt_n_out(autofdxt_n_out),.init_n_out(init_n_out),.slctin_n_out(slctin_n_out),
  .strobe_n_in(strobe_n),.autofdxt_n_in(autofdxt_n),.init_n_in(init_n),.slctin_n_in(slctin_n),
  .error_n(error_s),.slct(slct_s),.busy(busy_s),.pe(pe_s),.ack_n(ack_s),
  .intp_n(intp_n),.intp_oe(intp_oe),
  .lsr_probe(),.isr_probe(),.baud_probe());
 assign irq4=ints&&ints_oe;
 assign irq7=intp_oe&&!intp_n;
endmodule
