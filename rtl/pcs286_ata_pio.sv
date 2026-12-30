// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See COPYING.
// The PCS 286 fixed disk: one AT Attachment drive, Drive 0, no Drive 1, as
// the host sees it through its command and control block registers. Written
// from the AT Attachment Interface for Disk Drives (X3T10 791D revision 4c,
// ANSI X3.221; "ATA" below, clause and printed page) and the fixed disk calls
// of the PCS 286 BIOS 1.42 ("BIOS", F000 offsets). The machine record lists
// two drives, the Conner CP3022 (615 cylinders, 4 heads, 17 sectors) and the
// CP346 (805, 4, 26); model_40 selects the second. No manual of either drive
// is available: docs/ata-integration.md lists the readings and the unknowns.
//
// Host side: one register access per accepted request, held response.
// 1F0h-1F7h are the command block (CS1FX-) and 3F6h the control block
// register (CS3FX-, DA 110b), ATA 7.2 table 6, p.13. The data register moves
// 16-bit words; the ECC bytes of READ LONG and WRITE LONG move 8 bits wide
// (ATA 9.16 p.30, 9.29 p.35). rsp_error 1: not a drive register; 2: access
// width the register does not take.
// Image side: one request per 512-byte sector by logical block, held until
// its response. Logical blocks follow the CHS order of ATA 7.1 p.12.
`timescale 1ns/1ps
module pcs286_ata_pio #(parameter integer COMMAND_CYCLES=4)(
 input wire clk,reset,
 input wire req_valid,output wire req_ready,input wire req_write,req_word,req_debug,
 input wire [15:0] req_port,req_wdata,
 output reg rsp_valid=0,input wire rsp_ready,output reg [15:0] rsp_rdata=0,
 output reg [1:0] rsp_error=0,output wire irq14,
 input wire media_present,model_40,media_writable,
 output wire block_valid,input wire block_ready,output wire block_write,
 output wire [31:0] block_lba,
 input wire [7:0] block_read_index,output wire [15:0] block_read_data,
 input wire block_load_valid,input wire [7:0] block_load_index,input wire [15:0] block_load_data,
 input wire block_rsp_valid,output wire block_rsp_ready,input wire block_error
);
 // ECC_IN/ECC_OUT: the 8-bit ECC byte phase of READ LONG / WRITE LONG.
 localparam [2:0] IDLE=0,COMMAND=1,REQUEST=2,WAIT_BLOCK=3,PIO_IN=4,PIO_OUT=5,ECC_IN=6,ECC_OUT=7;
 // Error register bits, ATA 7.2.9 p.15.
 localparam [7:0] E_UNC=8'h40,E_IDNF=8'h10,E_ABRT=8'h04;
 reg [2:0] state=IDLE;
 // Command block registers; power-on values of ATA 8.1 p.18.
 reg [7:0] error_reg=1,count_reg=1,sector_reg=1,cyl_lo=0,cyl_hi=0,drive_head=0,control=0;
 reg [7:0] command_reg=0,features=0,heads=4,sectors=17,index=0;
 reg busy=0,drq=0,err=0,irq_pending=0,soft_reset=0;
 reg writing=0,verify_only=0,formatting=0,long_op=0,configured_40=0,old_present=0;
 reg [8:0] remaining=0,load_words=0;reg load_bad=0;reg [2:0] ecc_left=0;
 reg [31:0] lba=0;reg [15:0] delay_count=0;
 reg read_pending=0;
 // Drive 0 answers when DRV=0 (ATA 7.2.8 p.15); there is no drive without an image.
 wire selected=!drive_head[4]&&media_present;
 wire [31:0] capacity=configured_40?32'd83720:32'd41820;
 // ECC bytes moved by READ LONG / WRITE LONG. BIOS F000:69C6-69D4 reads 4
 // when the drive type has 17 sectors per track and 7 otherwise.
 wire [2:0] ecc_bytes=configured_40?3'd7:3'd4;
 // The CHS-to-block arithmetic is pipelined at the fabric clock. The command
 // block cannot be written while BSY is set and command execution waits five
 // edges, so all four stages settle first. Widths hold every register value,
 // so that an address beyond the drive fails instead of wrapping.
 localparam integer SCHEDULE_CYCLES=COMMAND_CYCLES<5?5:COMMAND_CYCLES;
 reg [23:0] cylinder_heads=0,track_number=0;
 reg [31:0] track_base=0,requested_lba=0;
 always @(posedge clk)begin
  cylinder_heads<={cyl_hi,cyl_lo}*heads;
  track_number<=cylinder_heads+{20'b0,drive_head[3:0]};
  track_base<=track_number*sectors;
  requested_lba<=track_base+{24'b0,sector_reg}-32'd1;
 end
 // L=1 (block addressing) is not offered by the drive (docs: unknown).
 wire legal_chs=!drive_head[6]&&heads!=0&&sectors!=0&&sector_reg!=0&&
               sector_reg<=sectors&&{4'b0,drive_head[3:0]}<heads&&requested_lba<capacity;
 wire legal_track=!drive_head[6]&&heads!=0&&sectors!=0&&
   {4'b0,drive_head[3:0]}<heads&&({1'b0,track_base}+{25'b0,sectors})<={1'b0,capacity};
 // Status, ATA 7.2.13 p.17: BSY DRDY DWF DSC DRQ CORR IDX ERR. Drive 0 shows
 // 00h for the absent Drive 1 (note 6). IDX stays 0 (docs: unknown).
 wire [7:0] status=!selected?8'h00:{busy,1'b1,1'b0,1'b1,drq,2'b0,err};
 wire control_port=req_port==16'h3f6;
 wire command_port=req_port>=16'h1f0&&req_port<=16'h1f7;
 wire data_port=req_port==16'h1f0;
 wire accept=req_valid&&req_ready;
 wire assert_srst=accept&&req_write&&!req_word&&!req_debug&&control_port&&req_wdata[2];
 wire ecc_phase=state==ECC_IN||state==ECC_OUT;
 assign req_ready=!reset&&!read_pending&&(!rsp_valid||rsp_ready);
 // INTRQ is driven while the drive is selected and nIEN=0 (ATA 7.2.6 p.14).
 assign irq14=irq_pending&&!control[1]&&!soft_reset&&selected;
 assign block_valid=!reset&&!soft_reset&&!assert_srst&&media_present&&state==REQUEST;
 assign block_write=writing;assign block_lba=lba;
 assign block_rsp_ready=!reset&&state==WAIT_BLOCK;
 // Sector buffer. Host writes (PIO_OUT) and image loads (WAIT_BLOCK of a
 // read) never overlap, nor do host reads (PIO_IN) and image reads of a
 // write: one simple dual-port RAM. block_read_data is defined while
 // block_write, one clock after its address.
 wire [15:0] buffer_q;
 wire host_buffer_write=accept&&req_write&&req_word&&!req_debug&&data_port&&
                        state==PIO_OUT&&drq&&selected&&!soft_reset;
 wire block_buffer_write=block_load_valid&&state==WAIT_BLOCK&&!writing&&!reset&&!soft_reset&&!assert_srst;
 pcs286_ata_sector_ram buffer(.clk(clk),.write(host_buffer_write||block_buffer_write),
  .write_address(host_buffer_write?index:block_load_index),.write_data(host_buffer_write?req_wdata:block_load_data),
  .read_address(writing?block_read_index:index),.q(buffer_q));
 // FORMAT TRACK: the buffer is not written to the media (ATA 9.8 p.24);
 // the track's sectors are written with zeros (note 9).
 assign block_read_data=formatting?16'b0:buffer_q;
 task failed(input [7:0] reason);
  begin state<=IDLE;busy<=0;drq<=0;err<=1;error_reg<=reason;irq_pending<=1;long_op<=0;end
 endtask
 // Reset values, ATA 8.1 p.18; programmed drive parameters are cleared.
 task defaults;
  begin
   count_reg<=1;sector_reg<=1;cyl_lo<=0;cyl_hi<=0;drive_head<=0;
   error_reg<=1;err<=0;drq<=0;busy<=0;irq_pending<=0;
   configured_40<=model_40;heads<=4;sectors<=model_40?8'd26:8'd17;
   remaining<=0;index<=0;state<=IDLE;writing<=0;verify_only<=0;formatting<=0;long_op<=0;ecc_left<=0;
  end
 endtask
 task advance_chs;
  begin
   lba<=lba+1'b1;
   if(sector_reg==sectors)begin
    sector_reg<=1;
    if({4'b0,drive_head[3:0]}==heads-1'b1)begin
     drive_head[3:0]<=0;{cyl_hi,cyl_lo}<={cyl_hi,cyl_lo}+16'd1;
    end else drive_head[3:0]<=drive_head[3:0]+1'b1;
   end else sector_reg<=sector_reg+1'b1;
  end
 endtask
 // One sector done. At the end the registers hold the last sector's address
 // (ATA 9.18 p.31, 9.32 p.36) and the sector count the sectors left.
 task sector_done;
  begin
   count_reg<=count_reg-1'b1;remaining<=remaining-1'b1;index<=0;long_op<=0;
   if(remaining==1)begin state<=IDLE;busy<=0;drq<=0;if(writing||verify_only)irq_pending<=1;end
   else begin
    advance_chs();
    if(lba+1'b1>=capacity)failed(E_IDNF);
    else if(writing)begin state<=PIO_OUT;busy<=0;drq<=1;irq_pending<=1;end
    else begin state<=REQUEST;busy<=1;drq<=0;end
   end
  end
 endtask
 initial if(COMMAND_CYCLES<1||COMMAND_CYCLES>65535)$fatal(1,"ATA command scheduler range");
 always @(posedge clk)begin
  if(reset)begin
   rsp_valid<=0;rsp_rdata<=0;rsp_error<=0;control<=0;soft_reset<=0;read_pending<=0;
   features<=0;command_reg<=0;delay_count<=0;lba<=0;load_words<=0;load_bad<=0;old_present<=0;defaults();
  end else begin
   old_present<=media_present;
   if(media_present&&!old_present&&state==IDLE&&!soft_reset)defaults();
   if(rsp_valid&&rsp_ready)rsp_valid<=0;
   if(read_pending)begin read_pending<=0;rsp_valid<=1;rsp_rdata<=buffer_q;rsp_error<=0;end
   // A Status read is the interrupt acknowledge (ATA 7.2.13 p.17); a
   // completion on the same edge sets it again.
   if(accept&&!req_write&&!req_word&&!req_debug&&req_port==16'h1f7&&selected)irq_pending<=0;
   if(soft_reset||assert_srst)begin
    // SRST holds the drive in reset with BSY set; no interrupt follows (ATA 8.1).
    busy<=1;drq<=0;irq_pending<=0;
    // An image transfer already accepted completes before the drive restarts.
    if(state!=WAIT_BLOCK||block_rsp_valid)begin
     state<=IDLE;
     if(!control[2]&&!assert_srst)begin soft_reset<=0;defaults();end
    end
   end else begin
    if(block_load_valid&&state==WAIT_BLOCK&&!writing)begin
     if(load_words<256&&{1'b0,block_load_index}==load_words)load_words<=load_words+1'b1;
     else load_bad<=1;
    end
    if(state==REQUEST&&block_ready&&media_present)begin state<=WAIT_BLOCK;load_words<=0;load_bad<=0;end
    if(state==WAIT_BLOCK&&block_rsp_valid)begin
     if(block_error||!media_present||(!writing&&(load_bad||!(load_words==256||
        (load_words==255&&block_load_valid&&block_load_index==255)))))failed(E_UNC);
     else if(formatting)begin
      if(remaining==1)begin state<=IDLE;busy<=0;drq<=0;formatting<=0;irq_pending<=1;end
      else begin remaining<=remaining-1'b1;lba<=lba+1'b1;state<=REQUEST;end
     end else if(writing||verify_only)sector_done();
     // ATA 10.1 p.37: DRQ set and BSY cleared before INTRQ.
     else begin state<=PIO_IN;busy<=0;drq<=1;irq_pending<=1;index<=0;end
    end
    if(state==COMMAND)begin
     if(delay_count!=0)delay_count<=delay_count-1'b1;
     // EXECUTE DRIVE DIAGNOSTIC ignores DRV (ATA 9.7 p.23): code 01h, no Drive 1.
     else if(command_reg==8'h90)begin error_reg<=1;err<=0;busy<=0;state<=IDLE;irq_pending<=1;end
     else if(!selected)begin state<=IDLE;busy<=0;end
     // INITIALIZE DRIVE PARAMETERS: values are not checked (ATA 9.12 p.29).
     else if(command_reg==8'h91)begin
      heads<={4'b0,drive_head[3:0]}+8'd1;sectors<=count_reg;
      state<=IDLE;busy<=0;irq_pending<=1;
     end else if(command_reg==8'h50)begin
      if(!legal_track)failed(E_IDNF);
      else if(count_reg!=sectors||!media_writable)failed(E_ABRT);
      else begin formatting<=1;writing<=1;verify_only<=0;
       remaining<={1'b0,sectors};lba<=track_base;index<=0;state<=PIO_OUT;busy<=0;drq<=1;end
     // RECALIBRATE: heads to cylinder 0 (ATA 9.20 p.32).
     end else if(command_reg[7:4]==4'h1)begin
      cyl_lo<=0;cyl_hi<=0;state<=IDLE;busy<=0;irq_pending<=1;
     // SEEK (ATA 9.21 p.32).
     end else if(command_reg[7:4]==4'h7)begin
      if(!legal_chs)failed(E_IDNF);else begin state<=IDLE;busy<=0;irq_pending<=1;end
     // READ / WRITE SECTORS, READ VERIFY, and the single-sector READ LONG /
     // WRITE LONG (ATA table 9 p.22; 9.16, 9.18, 9.19, 9.29, 9.32).
     end else if(command_reg[7:1]==7'h10||command_reg[7:1]==7'h11||command_reg[7:1]==7'h18||
                 command_reg[7:1]==7'h19||command_reg[7:1]==7'h20)begin
      if(!legal_chs)failed(E_IDNF);
      else if(command_reg[7:4]==4'h3&&!media_writable)failed(E_ABRT);
      else begin
       long_op<=command_reg[1];
       remaining<=command_reg[1]?9'd1:count_reg==0?9'd256:{1'b0,count_reg};
       lba<=requested_lba;index<=0;
       writing<=command_reg[7:4]==4'h3;verify_only<=command_reg[7:4]==4'h4;formatting<=0;
       // Class 2: DRQ for the first sector without an interrupt (ATA 10.2 p.38).
       if(command_reg[7:4]==4'h3)begin state<=PIO_OUT;busy<=0;drq<=1;end
       else state<=REQUEST;
      end
     // Every other code, NOP included, is an aborted command (ATA 9.13 p.29).
     end else failed(E_ABRT);
    end
    // An image removed before its request cannot leave the host busy.
    if(!media_present&&state!=IDLE&&state!=WAIT_BLOCK)failed(E_ABRT);
   end
   if(accept)begin
    rsp_valid<=1;rsp_rdata<=0;rsp_error<=0;
    if(!command_port&&!control_port)rsp_error<=1;
    else if((req_debug&&req_write)||(req_word&&!data_port)||(data_port&&(req_word==ecc_phase)))rsp_error<=2;
    else if(control_port)begin
     // Device control, ATA 7.2.6 p.14: SRST bit 2, nIEN bit 1.
     if(req_write)begin control<=req_wdata[7:0]&8'h06;if(req_wdata[2])soft_reset<=1;end
     // Alternate status: no interrupt acknowledge (ATA 7.2.1 p.14).
     else rsp_rdata<={8'b0,status};
    end else if(!req_write)begin
     // With BSY set every command block read returns Status (ATA 7.2.13).
     if(busy||soft_reset)rsp_rdata<={8'b0,status};
     else if(data_port)begin
      if(state==PIO_IN&&drq&&selected)begin
       // Registered buffer read; the response follows on the next edge.
       rsp_valid<=0;read_pending<=1;
       if(!req_debug)begin
        if(index!=255)index<=index+1'b1;
        else if(long_op)begin state<=ECC_IN;ecc_left<=ecc_bytes;end
        else sector_done();
       end
      end else if(state==ECC_IN&&drq&&selected)begin
       // The image holds no ECC bytes: they read 00h (docs: unknown).
       if(!req_debug)begin if(ecc_left==1)sector_done();else ecc_left<=ecc_left-1'b1;end
      end else rsp_rdata<=16'hffff;
     end else case(req_port[2:0])
      1:rsp_rdata<={8'b0,error_reg};
      2:rsp_rdata<={8'b0,count_reg};
      3:rsp_rdata<={8'b0,sector_reg};
      4:rsp_rdata<={8'b0,cyl_lo};
      5:rsp_rdata<={8'b0,cyl_hi};
      6:rsp_rdata<={8'b0,drive_head};
      7:rsp_rdata<={8'b0,status};
      default:begin end
     endcase
    end else if(data_port)begin
     if(state==PIO_OUT&&drq&&selected&&!soft_reset)begin
      if(index!=255)index<=index+1'b1;
      else if(long_op)begin state<=ECC_OUT;ecc_left<=ecc_bytes;end
      else begin index<=0;state<=REQUEST;drq<=0;busy<=1;end
     // WRITE LONG ECC bytes: the image holds none; they are not kept.
     end else if(state==ECC_OUT&&drq&&selected&&!soft_reset)begin
      if(ecc_left==1)begin index<=0;state<=REQUEST;drq<=0;busy<=1;end
      else ecc_left<=ecc_left-1'b1;
     end
    // The command block is written while BSY=0, also during DRQ: a new
    // command replaces the one in progress (ATA 9 p.21).
    end else if(!busy&&!soft_reset)case(req_port[2:0])
     1:features<=req_wdata[7:0];
     2:count_reg<=req_wdata[7:0];
     3:sector_reg<=req_wdata[7:0];
     4:cyl_lo<=req_wdata[7:0];
     5:cyl_hi<=req_wdata[7:0];
     6:drive_head<=req_wdata[7:0];
     7:begin
      if(selected||(media_present&&req_wdata[7:0]==8'h90))begin command_reg<=req_wdata[7:0];state<=COMMAND;busy<=1;err<=0;error_reg<=0;
       drq<=0;formatting<=0;long_op<=0;ecc_left<=0;irq_pending<=0;delay_count<=16'(SCHEDULE_CYCLES-1);end
     end
     default:begin end
    endcase
   end
  end
 end
endmodule

// One write port and one registered read port: one block RAM. Nothing is
// exposed before a complete image transfer.
module pcs286_ata_sector_ram(
 input wire clk,write,input wire [7:0] write_address,read_address,
 input wire [15:0] write_data,output reg [15:0] q
);
 reg [15:0] memory[0:255];
 always @(posedge clk)begin if(write)memory[write_address]<=write_data;q<=memory[read_address];end
endmodule
