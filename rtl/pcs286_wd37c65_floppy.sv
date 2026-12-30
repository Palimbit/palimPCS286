// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit)
// PCS286 floppy subsystem: the board's WD37C65 (palim_wd37c65 of
// palimPCPeripherals) on the device fabric at 3F2h, 3F4h, 3F5h and 3F7h,
// DRQ2/DACK2 of the HT101A DMA pair, IRQ 6, drive A on the byte media
// service of the MiSTer and EP55 tops, and the drive's disk change latch.
// See docs/wd37c65-integration.md. No timescale, as palim_wd37c65.
module pcs286_wd37c65_floppy #(
 // Frequency of clk: the PCS286 system clock, 48 MHz on MiSTer and EP55.
 parameter integer CLOCK_HZ=48_000_000,
 // Drive A: 1 = a drive on the media service, 0 = an empty bay.
 parameter integer DRIVE_A=1,
 // palim_wd37c65 drive type of drive A: 3 = 1.44 MB (reads 720 KB at 250
 // kbit/s and 1.44 MB at 500 kbit/s).
 parameter integer DRIVE_A_TYPE=3,
 // The media service fetches a sector from the host; allow it 2 s.
 parameter integer MEDIA_TIMEOUT_CLOCKS=96_000_000,
 // 1: drive_motor and drive_step for the sounds of the drive
 // (palimDriveSound); 0: both stay low.
 parameter integer DRIVE_EVENTS=0
)(
 input wire clk,reset,
 // Device fabric: one byte access to 3F2h/3F4h/3F5h/3F7h per access pulse,
 // answered by done with the byte the data bus carries.
 input wire access,writing,input wire [2:0] address,input wire [7:0] wdata,
 output wire idle,output reg done,output reg [7:0] rdata,
 output wire irq,dreq,
 // transfer: a DMA execution phase is in progress, main status CB set and
 // RQM, DIO and EXM clear (A/B p.8 Table 2), between the bytes as well.
 // DRQ is high only from each byte's request to its DACK (A/B p.2).
 output wire transfer,
 // DMA channel 2: dreq is DRQ2. dack_valid is a DACK2 cycle of the HT101A
 // 8237A, held until dack_done; its type is the channel's transfer type:
 // write (01) takes a byte from the controller (dack_rdata), read (10)
 // gives it dack_wdata, verify (00) takes a byte that goes nowhere. dack_end
 // closes the cycle, with T/C in dack_tc.
 input wire dack_valid,input wire [1:0] dack_type,input wire [7:0] dack_wdata,
 output reg dack_done,output reg [7:0] dack_rdata,
 input wire dack_end,dack_tc,
 // Byte media service of drive A: 720 KB or 1.44 MB images, byte addresses.
 input wire media_present,media_720,media_writable,
 output wire media_valid,input wire media_ready,output wire [20:0] media_address,output wire media_write,output wire [7:0] media_wdata,
 input wire media_rsp_valid,output wire media_rsp_ready,input wire [7:0] media_rdata,input wire media_error,
 // With DRIVE_EVENTS: drive A's motor output, and one clock for each step
 // pulse of a SEEK or RECALIBRATE on it. Observation only.
 output wire drive_motor,drive_step
);
 // ---- Register accesses.
 localparam [1:0] IO_IDLE=0,IO_ISSUE=1,IO_WAIT=2;
 reg [1:0] io_state;reg held_write;reg [2:0] held_address;reg [7:0] held_data;
 wire io_ready,io_rsp_valid,io_error;wire [7:0] io_rdata,io_driven;
 assign idle=io_state==IO_IDLE;
 always @(posedge clk)begin
  done<=0;
  if(reset)begin io_state<=IO_IDLE;held_write<=0;held_address<=0;held_data<=0;rdata<=0;end
  else case(io_state)
   IO_IDLE:if(access)begin held_write<=writing;held_address<=address;held_data<=wdata;io_state<=IO_ISSUE;end
   IO_ISSUE:if(io_ready)io_state<=IO_WAIT;
   // Bits the chip does not drive read 1, as an open data bus does: all of
   // 3F2h, bits 6:0 of 3F7h. An access the chip refuses (a read of 3F2h, a
   // write of 3F4h) is no bus error: the chip just does not answer.
   IO_WAIT:if(io_rsp_valid)begin done<=1;rdata<=held_write ? 8'h00:(io_rdata & io_driven) | ~io_driven;io_state<=IO_IDLE;end
   default:io_state<=IO_IDLE;
  endcase
 end
 // ---- DMA. A DACK2 cycle reaches the controller as one byte for it or
 // from it. The end of the cycle and T/C reach the controller together, at
 // the end of the DACK cycle. With DRQ2 gone when the cycle comes (a
 // software request, or the controller gave up) the data bus reads FFh and
 // the controller takes no part; a byte for the controller that it no
 // longer asks for when it arrives (overrun) is dropped.
 localparam [2:0] D_IDLE=0,D_TAKE=1,D_TAKEN=2,D_GIVE=3,D_GIVEN=4,D_END=5;
 reg [2:0] dma_state;reg [7:0] dma_byte;reg engaged;
 reg complete,complete_tc;
 wire fdc_drq,fdc_dma_ready,fdc_dma_rsp_valid,fdc_dma_error;wire [7:0] fdc_dma_rdata;
 assign dreq=fdc_drq;
 wire fdc_dma_valid=dma_state==D_TAKE || dma_state==D_GIVE;
 wire fdc_dma_write=dma_state==D_GIVE;
 always @(posedge clk)begin
  complete<=0;complete_tc<=0;dack_done<=0;
  if(reset)begin dma_state<=D_IDLE;dma_byte<=0;engaged<=0;dack_rdata<=0;end
  else case(dma_state)
   // A read transfer whose memory side failed ends without a data cycle.
   D_IDLE:if(dack_end)begin complete<=fdc_drq;complete_tc<=fdc_drq && dack_tc;end
   else if(dack_valid)begin
    if(!fdc_drq)begin dack_done<=1;dack_rdata<=8'hff;engaged<=0;dma_state<=D_END;end
    else if(dack_type==2'b10)begin dma_byte<=dack_wdata;dma_state<=D_GIVE;end
    else dma_state<=D_TAKE;
   end
   D_TAKE:if(fdc_dma_ready)dma_state<=D_TAKEN;
          else if(!fdc_drq)begin dack_done<=1;dack_rdata<=8'hff;engaged<=0;dma_state<=D_END;end
   D_TAKEN:if(fdc_dma_rsp_valid)begin
    dack_done<=1;dack_rdata<=fdc_dma_error ? 8'hff:fdc_dma_rdata;engaged<=!fdc_dma_error;dma_state<=D_END;
   end
   D_GIVE:if(!fdc_drq)begin dack_done<=1;engaged<=1;dma_state<=D_END;end
          else if(fdc_dma_ready)dma_state<=D_GIVEN;
   D_GIVEN:if(fdc_dma_rsp_valid)begin dack_done<=1;engaged<=1;dma_state<=D_END;end
   D_END:if(dack_end)begin complete<=engaged;complete_tc<=engaged && dack_tc;dma_state<=D_IDLE;end
   default:dma_state<=D_IDLE;
  endcase
 end
 // ---- Media. palim_wd37c65 asks for one byte of a sector: drive, LBA and
 // offset. Drive A's image is a flat byte array, LBA x 512 + offset.
 // A disk changed or taken out while the controller is busy (main status CB):
 // the sectors left of that command are not on the new disk, so all of them
 // answer with no data, also when the change falls between two sectors.
 localparam [2:0] NO_DATA=3'b001,DATA_ERROR=3'b110;
 localparam [1:0] M_IDLE=0,M_SEND=1,M_WAIT=2,M_REPLY=3;
 reg [1:0] media_state;reg [20:0] held_media_address;reg held_media_write;reg [7:0] held_media_wdata,reply_data;reg [2:0] reply_error;
 wire fdc_media_valid,fdc_media_write,fdc_media_rsp_ready,mark_deleted;
 wire [1:0] fdc_media_unit;wire [11:0] fdc_media_lba;wire [8:0] fdc_media_offset;wire [7:0] fdc_media_wdata;
 wire fdc_media_ready=media_state==M_IDLE;
 assign media_address=held_media_address;
 assign media_write=held_media_write;
 assign media_wdata=held_media_wdata;
 assign media_rsp_ready=media_state==M_WAIT;
 wire drive_a_media=DRIVE_A!=0 && media_present;
 /* verilator lint_off UNUSEDSIGNAL */
 wire [7:0] operations,msr;
 /* verilator lint_on UNUSEDSIGNAL */
 reg lost_disk,last_present,last_720;
 wire change=last_present!=media_present || (media_present && last_720!=media_720);
 wire lost=lost_disk || (change && msr[4]);
 assign media_valid=media_state==M_SEND && !lost;
 always @(posedge clk)begin
  if(reset)begin media_state<=M_IDLE;held_media_address<=0;held_media_write<=0;held_media_wdata<=0;reply_data<=0;reply_error<=0;end
  else case(media_state)
   M_IDLE:if(fdc_media_valid)begin
    held_media_address<={fdc_media_lba,fdc_media_offset};held_media_write<=fdc_media_write;held_media_wdata<=fdc_media_wdata;
    if(fdc_media_unit==0 && drive_a_media && !lost)media_state<=M_SEND;
    else begin reply_data<=0;reply_error<=NO_DATA;media_state<=M_REPLY;end
   end
   M_SEND:if(lost)begin reply_data<=0;reply_error<=NO_DATA;media_state<=M_REPLY;end
    else if(media_ready)media_state<=M_WAIT;
   M_WAIT:if(media_rsp_valid)begin reply_data<=media_rdata;reply_error<=lost ? NO_DATA:media_error ? DATA_ERROR:3'b000;media_state<=M_REPLY;end
   M_REPLY:if(fdc_media_rsp_ready)media_state<=M_IDLE;
   default:media_state<=M_IDLE;
  endcase
 end
 // ---- The drive's DSKCHG latch: set at reset and when a medium is inserted,
 // removed or replaced by one of the other size, cleared by a step pulse with
 // a medium in the drive.
 wire [1:0] step_pulse;reg changed;
 always @(posedge clk)begin
  last_present<=media_present;last_720<=media_720;
  if(reset)changed<=1;
  else if(change)changed<=1;
  else if(step_pulse[0] && drive_a_media)changed<=0;
 end
 always @(posedge clk)if(reset || !msr[4])lost_disk<=0;
  else if(change && msr[4])lost_disk<=1;
 // The drive's DSKCHG goes straight from the cable to the DCHG pin (pin 40).
 wire dchg_line=changed;
 wire [2:0] medium_a=!drive_a_media ? 3'd7:media_720 ? 3'd4:3'd6;
 /* verilator lint_off UNUSEDSIGNAL */
 wire irq_enable,drq_enable,rpm,motion_us_tick;
 wire [3:0] drive_select,state_probe,motion_srt;wire [1:0] motor_on,mode,control,motion_active,motion_started;
 /* verilator lint_on UNUSEDSIGNAL */
 assign transfer=msr[7:4]==4'b0001;
 // Straps, not read on a PCS286 board: single-speed drives (DRV high) and
 // the disk change input enabled (DCHGEN low). Drive B is not fitted.
 palim_wd37c65 #(.CLOCK_HZ(CLOCK_HZ),.MEDIA_TIMEOUT_CLOCKS(MEDIA_TIMEOUT_CLOCKS)) fdc(
  .clk(clk),.cold_reset(reset),.reset(reset),
  .io_valid(io_state==IO_ISSUE),.io_ready(io_ready),.io_write(held_write),.io_address(held_address),.io_wdata(held_data),
  .io_rsp_valid(io_rsp_valid),.io_rsp_ready(1'b1),.io_rdata(io_rdata),.io_error(io_error),.io_rdata_driven(io_driven),
  .two_speed_spindle(1'b0),.dchg_enable(1'b1),
  .drive_installed({1'b0,DRIVE_A!=0}),.drive_type({2'd0,2'(DRIVE_A_TYPE)}),.media_type({3'd7,medium_a}),
  .media_present({1'b0,drive_a_media}),.write_protected({1'b1,!media_writable}),.disk_changed({1'b0,dchg_line}),
  .irq(irq),.drq(fdc_drq),.irq_enable(irq_enable),.drq_enable(drq_enable),
  .tc(complete_tc),.dma_complete(complete),
  .dma_valid(fdc_dma_valid),.dma_ready(fdc_dma_ready),.dma_write(fdc_dma_write),.dma_wdata(dma_byte),
  .dma_rsp_valid(fdc_dma_rsp_valid),.dma_rsp_ready(1'b1),.dma_rdata(fdc_dma_rdata),.dma_error(fdc_dma_error),
  .media_valid(fdc_media_valid),.media_ready(fdc_media_ready),.media_write(fdc_media_write),
  .media_unit(fdc_media_unit),.media_lba(fdc_media_lba),.media_offset(fdc_media_offset),.media_wdata(fdc_media_wdata),.media_mark_deleted(mark_deleted),
  .media_rsp_valid(media_state==M_REPLY),.media_rsp_ready(fdc_media_rsp_ready),.media_rdata(reply_data),.media_error(reply_error),.media_deleted(1'b0),
  .drive_select(drive_select),.motor_on(motor_on),.rpm(rpm),.step_pulse(step_pulse),
  .mode(mode),.control(control),.operations(operations),.msr(msr),.state_probe(state_probe),
  .motion_us_tick(motion_us_tick),.motion_active(motion_active),.motion_srt(motion_srt),.motion_started(motion_started));
 generate if(DRIVE_EVENTS!=0)begin:events
  // The first step pulse comes at once, step_pulse; the others 16-SRT periods
  // of the controller's free-running 1 ms timer apart. The timer is 2000
  // controller microseconds from the same reset (A/B p.24, p.25).
  reg [10:0] timer;reg [4:0] left;reg step;
  wire unit=motion_us_tick && timer==11'd1999;
  always @(posedge clk)begin
   step<=0;
   if(reset)begin timer<=0;left<=0;end
   else begin
    if(motion_us_tick)timer<=unit ? 11'd0:timer+11'd1;
    if(step_pulse[0])begin step<=1;left<=5'd16-{1'b0,motion_srt};end
    else if(!motion_active[0])left<=0;
    else if(unit && left!=0)begin
     if(left==5'd1)begin step<=1;left<=5'd16-{1'b0,motion_srt};end else left<=left-5'd1;
    end
   end
  end
  assign drive_motor=motor_on[0];assign drive_step=step;
 end else begin:no_events
  assign drive_motor=1'b0;assign drive_step=1'b0;
 end endgenerate
 /* verilator lint_off UNUSEDSIGNAL */
 wire unused=io_error^mark_deleted^step_pulse[1];
 /* verilator lint_on UNUSEDSIGNAL */
endmodule
