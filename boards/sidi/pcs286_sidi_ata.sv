// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See COPYING.
// The fixed disk of pcs286_ata_pio (same registers, commands, sources and
// ports) in less logic: the command block registers are in the unused half of
// the sector buffer's block RAM, and one 8-bit adder does the address
// arithmetic, the checks and the counts under a program in a second one.
// What the host can notice:
//  - BSY lasts up to 150 clocks after a command (6 in pcs286_ata_pio), and up
//    to 80 more before the next sector. After a reset, a new image or the last
//    word of a read, the next access waits instead, for up to 80 clocks.
//  - A register read responds one clock later, as a data read does.
//  - The block of each sector is computed from the command block registers. A
//    host that rewrites them during a multiple-sector transfer moves it.
// Features (1F1h written) has no effect and is not kept.
`timescale 1ns/1ps
module pcs286_sidi_ata(
 // board_reset: the reset of the machine. As SRST, it waits for the sector on
 // its way; Device Control, Status and the command block start anew.
 input wire clk,reset,board_reset,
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
 localparam [2:0] IDLE=0,RUN=1,REQUEST=2,WAIT_BLOCK=3,PIO_IN=4,PIO_OUT=5,ECC_IN=6,ECC_OUT=7;

 // ---- Block RAM: 000h-0FFh the sector, 100h-11Fh registers and constants.
 // 2-6 are the command block registers at their port numbers, 1 is Error.
 localparam [4:0] ERR=1,CNT=2,SEC=3,CLO=4,CHI=5,DRH=6,HDS=8,SPT=9,LEFT=10,
  C0=16,C1=17,C4=18,C17=19,C26=20,C10=21,C40=22,CFF=23;
 (* ramstyle="M9K" *) reg [15:0] ram[0:511];
 reg [15:0] q;wire [7:0] b=q[7:0];

 // ---- Program. A step works on the byte that the step before addressed.
 // address of the next byte
 localparam integer A=0;
 // sum = (X0 ? 0:a) + (byte, inverted with NOT, its low nibble with NIB) + ONE
 localparam [31:0] X0=1<<5,NOT=1<<6,NIB=1<<7,ONE=1<<8;
 // a <= sum; {a,p} <= {a + (p[0] ? byte:0),p}/2; p <= {byte,p/256}; write sum
 localparam [31:0] LOAD=1<<9,MUL=1<<10,PUSH=1<<11,WR=1<<12;
 localparam integer W=13;                 // address of the write, 4 bits
 localparam [31:0] TRACK=1<<17;           // the command becomes FORMATTING
 localparam [31:0] END=1<<18;             // state <= target[2:0], IRQ, ERROR
 localparam integer C=19;                 // condition of the jump, 4 bits
 localparam [31:0] BY=32'd1<<23;          // the command replaces target[2:0]
 localparam integer T=24;
 localparam [31:0] IRQ=32'd8<<T,FAIL=32'd16<<T;
 localparam [3:0] ALWAYS=1,Z=2,NZ=3,CY=4,NC=5,BEYOND=6,LBA_BIT=7,READ_ONLY=8,LONG=9,WRITE=10,READ=11,BIG=12;
 localparam [31:0] GO=32'(ALWAYS)<<C;
 // Commands, the first eight entries of the program. NEXT_SECTOR takes the
 // place of ABORT once the first sector is done.
 localparam [2:0] ABORT=0,NEXT_SECTOR=0,DIAGNOSTIC=1,PARAMETERS=2,RECALIBRATE=3,SEEK=4,TRANSFER=5,FORMAT=6,FORMATTING=7;
 localparam integer DEFAULTS=8,SECTOR_DONE=9,TRACK_DONE=10,UNCORRECTED=11,ABORTED=12,NOT_FOUND=14,
  DEF=16,PAR=26,REC=29,CHK=32,FCK=38,LBA=43,MUL1=47,OFFSET=72,OFF=80,MUL2=83,RESULT=112,
  SKR=120,TRN=122,FMT=129,TRK=134,NXR=138,NXT=142,HEAD=148,CYL=154,FIN=159,LAST=162;
 (* ramstyle="M9K" *) reg [31:0] rom[0:255];
 integer i;
 initial begin
  for(i=0;i<512;i=i+1)ram[i]=0;
  ram[256+C1]=1;ram[256+C4]=4;ram[256+C17]=17;ram[256+C26]=26;ram[256+C10]=16'h10;ram[256+C40]=16'h40;ram[256+CFF]=16'hff;
  for(i=0;i<256;i=i+1)rom[i]=GO|ABORTED<<T;
  // Entries. Error is 0 from the start of a command.
  rom[ABORT]      =GO|ABORTED<<T;
  rom[DIAGNOSTIC] =C1|GO|13<<T;
  rom[PARAMETERS] =C0|GO|PAR<<T;
  rom[RECALIBRATE]=C0|GO|REC<<T;
  rom[SEEK]       =C0|GO|CHK<<T;
  rom[TRANSFER]   =C0|GO|CHK<<T;
  rom[FORMAT]     =C0|GO|FCK<<T;
  rom[DEFAULTS]   =C1|GO|DEF<<T;
  rom[SECTOR_DONE]=CFF|GO|NXT<<T;
  rom[TRACK_DONE] =CFF|GO|LAST<<T;
  rom[UNCORRECTED]=C40|GO|15<<T;
  rom[ABORTED]    =C4|GO|15<<T;
  rom[13]         =X0|WR|ERR<<W|END|IRQ|32'(IDLE)<<T;      // diagnostic code 01h, no error
  rom[NOT_FOUND]  =C10;
  rom[15]         =X0|WR|ERR<<W|END|FAIL|IRQ|32'(IDLE)<<T;
  // Reset values, ATA 8.1 p.18.
  rom[DEF]  =C1|X0|WR|ERR<<W;
  rom[DEF+1]=C1|X0|WR|CNT<<W;
  rom[DEF+2]=C0|X0|WR|SEC<<W;
  rom[DEF+3]=C0|X0|WR|CLO<<W;
  rom[DEF+4]=C0|X0|WR|CHI<<W;
  rom[DEF+5]=C4|X0|WR|DRH<<W;
  rom[DEF+6]=C17|X0|WR|HDS<<W|32'(BIG)<<C|(DEF+8)<<T;
  rom[DEF+7]=X0|WR|SPT<<W|END|32'(IDLE)<<T;
  rom[DEF+8]=C26;
  rom[DEF+9]=X0|WR|SPT<<W|END|32'(IDLE)<<T;
  // INITIALIZE DRIVE PARAMETERS: values are not checked (ATA 9.12 p.29).
  rom[PAR]  =DRH|X0|WR|ERR<<W;
  rom[PAR+1]=CNT|X0|NIB|ONE|WR|HDS<<W;
  rom[PAR+2]=X0|WR|SPT<<W|END|IRQ|32'(IDLE)<<T;
  // RECALIBRATE: heads to cylinder 0 (ATA 9.20 p.32).
  rom[REC]  =C0|X0|WR|ERR<<W;
  rom[REC+1]=C0|X0|WR|CLO<<W;
  rom[REC+2]=X0|WR|CHI<<W|END|IRQ|32'(IDLE)<<T;
  // The address against the geometry. L=1 is not offered.
  rom[CHK]  =DRH|X0|WR|ERR<<W;
  rom[CHK+1]=HDS|X0|NIB|LOAD|32'(LBA_BIT)<<C|NOT_FOUND<<T;
  rom[CHK+2]=SEC|NOT|ONE|32'(CY)<<C|NOT_FOUND<<T;          // head >= heads
  rom[CHK+3]=SPT|X0|LOAD|32'(Z)<<C|NOT_FOUND<<T;           // sector = 0
  rom[CHK+4]=DRH|NOT|32'(CY)<<C|NOT_FOUND<<T;              // sector > sectors
  rom[CHK+5]=DRH|GO|LBA<<T;
  rom[FCK]  =DRH|X0|WR|ERR<<W;
  rom[FCK+1]=HDS|X0|NIB|LOAD|32'(LBA_BIT)<<C|NOT_FOUND<<T;
  rom[FCK+2]=SPT|NOT|ONE|32'(CY)<<C|NOT_FOUND<<T;
  rom[FCK+3]=DRH|X0|32'(Z)<<C|NOT_FOUND<<T;                // sectors = 0
  rom[FCK+4]=DRH|GO|LBA<<T;
  // {a,p} = ((cylinder*heads + head)*sectors + offset): the address of ATA
  // 7.1 p.12, 32 bits, so that one beyond the drive fails instead of wrapping.
  rom[LBA]  =CLO|X0|NIB|LOAD;
  rom[LBA+1]=CHI|PUSH;
  rom[LBA+2]=C0|PUSH;
  rom[LBA+3]=HDS|PUSH;
  for(i=0;i<24;i=i+1)rom[MUL1+i]=HDS|MUL;
  rom[MUL1+24]=CFF|GO|BY|OFFSET<<T;
  // The offset of the sector in its track.
  rom[OFFSET+NEXT_SECTOR]=SEC|X0|LOAD|GO|OFF<<T;
  rom[OFFSET+SEEK]       =SEC|X0|LOAD|GO|OFF<<T;
  rom[OFFSET+TRANSFER]   =SEC|X0|LOAD|GO|OFF<<T;
  rom[OFFSET+FORMAT]     =SPT|X0|LOAD|GO|OFF<<T;           // the last one, to check
  rom[OFFSET+FORMATTING] =SPT|GO|(OFF+1)<<T;
  rom[OFF]  =SPT|LOAD|GO|MUL2<<T;                          // the number less 1
  rom[OFF+1]=LEFT|X0|LOAD;
  rom[OFF+2]=SPT|NOT|ONE|LOAD;                             // sectors - left
  for(i=0;i<24;i=i+1)rom[MUL2+i]=SPT|MUL;
  rom[MUL2+24]=GO|BY|RESULT<<T;
  rom[RESULT+NEXT_SECTOR]=GO|NXR<<T;
  rom[RESULT+SEEK]       =GO|SKR<<T;
  rom[RESULT+TRANSFER]   =GO|TRN<<T;
  rom[RESULT+FORMAT]     =CNT|GO|FMT<<T;
  rom[RESULT+FORMATTING] =SPT|GO|TRK<<T;
  // SEEK (ATA 9.21 p.32).
  rom[SKR]  =32'(BEYOND)<<C|NOT_FOUND<<T;
  rom[SKR+1]=END|IRQ|32'(IDLE)<<T;
  // READ / WRITE SECTORS, READ VERIFY, and the single-sector READ LONG and
  // WRITE LONG. Class 2 sets DRQ for the first sector without an interrupt
  // (ATA 10.2 p.38).
  rom[TRN]  =32'(BEYOND)<<C|NOT_FOUND<<T;
  rom[TRN+1]=CNT|32'(READ_ONLY)<<C|ABORTED<<T;
  rom[TRN+2]=C1|X0|WR|LEFT<<W|32'(LONG)<<C|(TRN+6)<<T;
  rom[TRN+3]=32'(WRITE)<<C|(TRN+5)<<T;
  rom[TRN+4]=END|32'(REQUEST)<<T;
  rom[TRN+5]=END|32'(PIO_OUT)<<T;
  rom[TRN+6]=X0|WR|LEFT<<W|GO|(TRN+3)<<T;
  // FORMAT TRACK: the count must be the sectors of the track.
  rom[FMT]  =SPT|X0|LOAD|32'(BEYOND)<<C|NOT_FOUND<<T;
  rom[FMT+1]=SPT|NOT|ONE|32'(NZ)<<C|ABORTED<<T;
  rom[FMT+2]=X0|WR|LEFT<<W|32'(READ_ONLY)<<C|ABORTED<<T;
  rom[FMT+3]=DRH|TRACK|GO|LBA<<T;
  // The buffer is asked for before the first sector only.
  rom[TRK]  =LEFT|X0|LOAD;
  rom[TRK+1]=NOT|ONE|32'(Z)<<C|(TRN+5)<<T;
  rom[TRK+2]=END|32'(REQUEST)<<T;
  rom[NXR]  =32'(BEYOND)<<C|NOT_FOUND<<T;
  rom[NXR+1]=32'(WRITE)<<C|(NXR+3)<<T;
  rom[NXR+2]=END|32'(REQUEST)<<T;
  rom[NXR+3]=END|IRQ|32'(PIO_OUT)<<T;
  // One sector done. At the end the registers hold the last sector's address
  // (ATA 9.18 p.31, 9.32 p.36) and the sector count the sectors left.
  rom[NXT]  =CNT|X0|LOAD;
  rom[NXT+1]=LEFT|WR|CNT<<W;
  rom[NXT+2]=SEC|WR|LEFT<<W|32'(Z)<<C|FIN<<T;
  rom[NXT+3]=SPT|X0|LOAD;
  rom[NXT+4]=SEC|NOT|ONE|32'(Z)<<C|HEAD<<T;
  rom[NXT+5]=DRH|X0|ONE|WR|SEC<<W|GO|LBA<<T;
  rom[HEAD]  =C1;
  rom[HEAD+1]=DRH|X0|WR|SEC<<W;
  rom[HEAD+2]=HDS|X0|NIB|ONE|LOAD;
  rom[HEAD+3]=DRH|NOT|ONE|32'(Z)<<C|CYL<<T;
  rom[HEAD+4]=X0|ONE|WR|DRH<<W;
  rom[HEAD+5]=DRH|GO|LBA<<T;
  rom[CYL]  =HDS|X0|LOAD;                                  // head = heads-1: to 0
  rom[CYL+1]=C0|NOT|ONE|LOAD;
  rom[CYL+2]=CLO|ONE|WR|DRH<<W;
  rom[CYL+3]=CHI|X0|ONE|WR|CLO<<W|32'(NC)<<C|(HEAD+5)<<T;
  rom[CYL+4]=X0|ONE|WR|CHI<<W|GO|(HEAD+5)<<T;
  rom[FIN]  =32'(READ)<<C|(FIN+2)<<T;
  rom[FIN+1]=END|IRQ|32'(IDLE)<<T;
  rom[FIN+2]=END|32'(IDLE)<<T;
  rom[LAST]  =LEFT|X0|LOAD;
  rom[LAST+1]=DRH|WR|LEFT<<W|32'(NZ)<<C|LBA<<T;
  rom[LAST+2]=END|IRQ|32'(IDLE)<<T;
 end

 reg [2:0] state=IDLE,command=0;reg [7:0] pc=DEFAULTS,next_pc;reg [31:0] step;
 wire enter;wire [3:0] entry;
 reg [7:0] a=0;reg [23:0] p=0;reg [7:0] index=0;
 reg err=0,irq_pending=0,soft_reset=0,quiet=0;reg [2:1] control=0;
 reg drive1=0,writing=0,verify_only=0,long_op=0,configured_40=0,old_present=0;
 reg loaded=0,load_bad=0,read_pending=0,read_word=0;
 wire running=state==RUN;
 // Status, ATA 7.2.13 p.17: BSY DRDY DWF DSC DRQ CORR IDX ERR.
 wire busy=running||state==REQUEST||state==WAIT_BLOCK||soft_reset,drq=state[2]&&!soft_reset;
 wire selected=!drive1&&media_present;
 wire [7:0] status=!selected?8'h00:{busy,1'b1,1'b0,1'b1,drq,2'b0,err};
 wire control_port=req_port==16'h3f6;
 wire command_port=req_port[15:3]==13'h003e;
 wire data_port=command_port&&req_port[2:0]==0;
 assign req_ready=!reset&&!read_pending&&(!rsp_valid||rsp_ready)&&!(running&&quiet&&!soft_reset);
 wire accept=req_valid&&req_ready;
 wire assert_srst=accept&&req_write&&!req_word&&!req_debug&&control_port&&req_wdata[2];
 wire reset_drive=assert_srst||board_reset;
 assign irq14=irq_pending&&!control[1]&&!soft_reset&&selected;
 assign block_valid=!reset&&!soft_reset&&!reset_drive&&media_present&&state==REQUEST;
 assign block_write=writing;assign block_lba={15'b0,p[16:0]};
 assign block_rsp_ready=!reset&&state==WAIT_BLOCK;
 assign block_read_data=q;

 // ---- Accesses that move data or registers.
 wire legal=accept&&!(req_debug&&req_write)&&!(req_word&&!data_port)&&!(data_port&&req_word==(state==ECC_IN||state==ECC_OUT));
 wire at_data=legal&&data_port&&drq&&selected,at_register=legal&&command_port&&!data_port&&!busy;
 wire host_in=at_data&&!req_write&&(state==PIO_IN||state==ECC_IN);
 wire host_out=at_data&&req_write&&(state==PIO_OUT||state==ECC_OUT);
 wire host_word=(host_in&&!req_debug)||host_out;
 wire start=at_register&&req_write&&req_port[2:0]==7&&(selected||(media_present&&req_wdata[7:0]==8'h90));
 wire load=block_load_valid&&state==WAIT_BLOCK&&!writing;
 wire load_next=load&&!loaded&&block_load_index==index;
 wire full=index==8'hff;
 // ECC bytes moved by READ LONG / WRITE LONG. BIOS F000:69C6-69D4 reads 4
 // when the drive type has 17 sectors per track and 7 otherwise.
 wire last_word=state[1] ? index[2:0]=={configured_40,1'b1,!configured_40}:full;

 // ---- The step.
 wire [7:0] other={b[7:4] & {4{!step[7]}},b[3:0]} ^ {8{step[6]}};
 wire [7:0] operand=other & {8{!step[10] || p[0]}};
 wire [8:0] sum={1'b0,step[5] ? 8'h00:a}+{1'b0,operand}+{8'b0,step[8]};
 wire beyond=a!=0||p[23:17]!=0||p[16:0]>=(configured_40?17'd83720:17'd41820);
 reg jump;
 always @*begin
  case(step[C+:4])
   ALWAYS:jump=1;
   Z:jump=sum[7:0]==0;
   NZ:jump=sum[7:0]!=0;
   CY:jump=sum[8];
   NC:jump=!sum[8];
   BEYOND:jump=beyond;
   LBA_BIT:jump=b[6];
   READ_ONLY:jump=writing&&!media_writable;
   LONG:jump=long_op;
   WRITE:jump=writing;
   READ:jump=!writing&&!verify_only;
   BIG:jump=configured_40;
   default:jump=0;
  endcase
  next_pc=jump ? {step[T+3+:5],step[T+:3] | ({3{step[23]}} & command)}:pc+8'd1;
  if(!running)next_pc=pc;
  if(enter)next_pc={4'b0,entry};
 end
 // ---- What starts the program.
 wire restart=reset||((soft_reset||reset_drive)&&(state!=WAIT_BLOCK||block_rsp_valid));
 wire inserted=media_present&&!old_present&&state==IDLE&&!soft_reset;
 wire removed=!media_present&&state!=IDLE&&!running&&state!=WAIT_BLOCK;
 wire answered=state==WAIT_BLOCK&&block_rsp_valid;
 wire bad=block_error||!media_present||(!writing&&(load_bad||!(loaded||(load_next&&full))));
 wire sector_in=answered&&!bad&&!writing&&!verify_only;
 wire sector_read=host_in&&!req_debug&&last_word&&(state==ECC_IN||!long_op);
 assign enter=restart||inserted||removed||start||(answered&&!sector_in)||sector_read;
 reg [2:0] requested;
 always @*begin
  casez(req_wdata[7:0])
   8'h90:requested=DIAGNOSTIC;
   8'h91:requested=PARAMETERS;
   8'h50:requested=FORMAT;
   8'h1?:requested=RECALIBRATE;
   8'h7?:requested=SEEK;
   8'b0010_00??,8'b0011_00??,8'b0100_000?:requested=TRANSFER;
   default:requested=ABORT;
  endcase
 end
 assign entry=restart||inserted ? 4'(DEFAULTS):removed ? 4'(ABORT):start ? {1'b0,requested}:
  answered&&bad ? 4'(UNCORRECTED):command==FORMATTING ? 4'(TRACK_DONE):4'(SECTOR_DONE);

 // ---- The RAMs.
 wire step_write=running&&step[12];
 wire register_write=at_register&&req_write&&req_port[2:0]!=1&&req_port[2:0]!=7;
 wire [8:0] write_address=running ? {5'b10000,step[W+:4]}:load ? {1'b0,block_load_index}:data_port ? {1'b0,index}:{6'b100000,req_port[2:0]};
 wire [15:0] write_data=running ? {8'b0,sum[7:0]}:load ? block_load_data:req_wdata;
 wire block_side=state[2:1]==2'b01&&writing;
 // FORMAT TRACK: the buffer is not written to the media (ATA 9.8 p.24);
 // the track's sectors are written with zeros (note 9).
 wire [8:0] read_address=running ? {4'b1000,step[A+:5]}:block_side ? command==FORMATTING ? {4'b1000,C0}:{1'b0,block_read_index}:
  data_port ? {1'b0,index}:{6'b100000,req_port[2:0]};
 always @(posedge clk)begin
  if(step_write||load||(host_out&&state==PIO_OUT)||register_write)ram[write_address]<=write_data;
  q<=ram[read_address];
  step<=rom[next_pc];
 end

 always @(posedge clk)begin
  pc<=next_pc;
  if(running)begin
   if(step[9])a<=sum[7:0];
   if(step[10])begin a<=sum[8:1];p<={sum[0],p[23:1]};end
   if(step[11])p<={b,p[23:8]};
   if(step[17])command<=FORMATTING;
  end
  // ---- Responses.
  if(rsp_valid&&rsp_ready)rsp_valid<=0;
  if(read_pending)begin read_pending<=0;rsp_valid<=1;rsp_rdata<={read_word?q[15:8]:8'b0,b};end
  if(accept)begin
   rsp_valid<=1;read_word<=req_word;
   rsp_error<=!command_port&&!control_port?2'd1:!legal?2'd2:2'd0;
   rsp_rdata<=!legal||req_write||!(command_port||control_port)||(at_data&&state==ECC_IN)?16'h0000:
    data_port&&!busy?16'hffff:{8'b0,status};
   if((host_in&&state==PIO_IN)||(at_register&&!req_write&&req_port[2:0]!=7))begin rsp_valid<=0;read_pending<=1;end
   if(legal&&control_port&&req_write)control<=req_wdata[2:1];
   if(register_write&&req_port[2:0]==6)drive1<=req_wdata[4];
  end
  // ---- The transfer.
  if(load)begin if(load_next)begin if(full)loaded<=1;end else load_bad<=1;end
  if(state==REQUEST)begin loaded<=0;load_bad<=0;if(block_ready&&media_present)state<=WAIT_BLOCK;end
  if(host_word||load_next)index<=index+8'd1;
  if(host_word&&last_word)begin
   index<=0;
   if(state==PIO_IN)state<=ECC_IN;
   if(state[0])state<=state==PIO_OUT&&long_op?ECC_OUT:REQUEST;
  end
  // A Status read is the interrupt acknowledge (ATA 7.2.13 p.17).
  if(legal&&command_port&&!req_write&&!req_debug&&req_port[2:0]==7&&selected)irq_pending<=0;
  // ATA 10.1 p.37: DRQ set and BSY cleared before INTRQ.
  if(sector_in)begin state<=PIO_IN;irq_pending<=1;end
  if(running&&step[18])begin
   state<=step[T+:3];if(step[T+3])irq_pending<=1;if(step[T+4])err<=1;
  end
  if(state==IDLE||restart)old_present<=media_present;
  if(enter)begin
   state<=RUN;index<=0;quiet<=sector_read||inserted||restart;
   if(sector_read||answered)if(command!=FORMATTING)command<=NEXT_SECTOR;
  end
  if(start)begin
   command<=requested;writing<=req_wdata[7:4]==4'h3||req_wdata[7:0]==8'h50;verify_only<=req_wdata[7:4]==4'h4;
   long_op<=req_wdata[1];err<=0;irq_pending<=0;
  end
  if(restart||inserted)begin err<=0;irq_pending<=0;drive1<=0;configured_40<=model_40;end
  if(reset_drive)soft_reset<=1;else if(restart&&!control[2])soft_reset<=0;
  if(soft_reset||reset_drive)irq_pending<=0;
  if(board_reset)begin rsp_valid<=0;read_pending<=0;control<=0;end
  if(reset)begin
   rsp_valid<=0;read_pending<=0;control<=0;soft_reset<=0;
  end
 end
endmodule
