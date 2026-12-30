// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Derived from m396f_mister_cd_image.sv
// of the palimM396F core, by the same author; docs/mister-cdrom.md.
// MiSTer side of the CD-ROM drive: the disc of palim_cdrom_atapi from two
// hps_io image slots (WIDE=0, BLKSZ=2: 512 blocks of one byte).
//
// Slot A (menu "CD-ROM"):
// - an ISO image: a multiple of 2048 bytes, from 32 KiB to 2 GiB less one
//   block. One data track of 2048-byte blocks, LBA 0 first;
// - a CUE sheet: any size up to 32767 bytes. The sheet gives the track table
//   and its sectors are those of the BIN image of slot B, 2352 bytes each.
//   There is a disc once both are mounted and agree;
// - size 0, or anything else: no disc.
// Slot B (menu "CD image"): the one image file the CUE sheet describes.
//
// CUE sheet, the subset taken (one command per line, keywords in any case):
//   FILE <name> <type>       one only
//   TRACK <nn> <mode>        nn = 1, 2, ... in order; AUDIO or MODE1/2352
//   INDEX 00|01 <mm:ss:ff>   positions in the image, 75 frames per second;
//                            other index numbers are ignored
//   PREGAP <mm:ss:ff>        silence before the track that is not in the image
// A second FILE, another mode, POSTGAP or a track without INDEX 01 rejects the
// sheet; other lines are skipped. A track's disc LBAs are its image positions
// plus the PREGAPs up to it; LBA 0 is image sector 0.
// The sheet is parsed as its bytes arrive, one per clock at most.
//
// A changed disc is first removed and then inserted: media_present goes to 0,
// the drive side answers, the track table and the disc's size change, and
// media_present returns. media_change is one clock at each step.
//
// Transfers. The drive asks for one image sector (2048 or 2352 bytes). The
// 512-byte blocks that hold it are one request to the host (sd_blk_cnt), so a
// sector waits for the host once: hps_io gives a byte at most every fourth
// clock, so a word is held for longer than the two flip-flops of its toggle
// take. A request that is not acknowledged within HOST_TIMEOUT clocks or is
// too short ends the sector with sec_done_error; the words missing are
// zeros. A request that ran out of time becomes late: it stays up until the
// host serves it, what it brings is dropped, and the next one waits for that.
// One whose image changes before the host starts is taken back: the host would
// serve it from the new image.
//
// hps_io cannot be held up, and the drive may leave sec_rd_ready low at any
// word: up to 16 words wait in a queue. A word that finds it full is lost:
// the sector comes out one short and ends with sec_done_error.
// The queue is deeper than the drives need. palim_cdrom_atapi never waits.
// palim_cdrom_atapi_small waits in the clock in which it takes an access to
// its registers, and takes one every third clock at most: one clock of clk,
// 21 ns at 48 MHz, is its longest wait. A word comes every eight clocks of
// clk_sys at most, 142 ns at 56.25 MHz, which is six clocks of clk or more. So
// one word waits at most. Sixteen words are 2.3 us, 109 clocks of clk, and the
// memory block that holds them would be no smaller with fewer.
// drive_reset is the reset of the drive: what is left of its sector is taken
// here and dropped, and the next request waits until the slot is quiet again.
//
// Clock domains: toggles and levels cross through two flip-flops; the data
// they announce are held meanwhile. pcs286_cdrom.sdc has the exceptions.
`timescale 1ns/1ps
module pcs286_mister_cd_image #(parameter integer HOST_TIMEOUT=56250000)(
 // hps_io, clk_sys: the bits of slots {B,A}.
 input wire clk_sys,
 input wire [1:0] img_mounted,input wire [63:0] img_size,
 output wire [31:0] sd_lba,output reg [5:0] sd_blk_cnt=0,output reg [1:0] sd_rd=0,input wire [1:0] sd_ack,
 input wire [7:0] sd_buff_dout,input wire sd_buff_wr,
 // The disc side of palim_cdrom_atapi, clk.
 input wire clk,drive_reset,
 output reg media_present=0,media_change=0,
 output wire media_raw,output wire [6:0] media_last_track,output wire [19:0] media_leadout,
 input wire [6:0] toc_addr,output wire [80:0] toc_data,
 input wire sec_req_valid,output wire sec_req_ready,input wire [19:0] sec_req_lba,
 output wire sec_rd_valid,input wire sec_rd_ready,output wire [15:0] sec_rd_data,
 output wire sec_done_valid,input wire sec_done_ready,output wire sec_done_error);

 // ------------------------------------------------ held across the clocks
 // clk_sys to clk.
 reg host_present=0,host_raw=0,host_error=0,word_toggle=0,done_toggle=0;
 reg [19:0] host_leadout=0;reg [6:0] tracks=0;
 reg [15:0] host_word=0;
 // clk to clk_sys.
 reg req_toggle=0;reg [19:0] req_lba=0;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] present_sync=0,word_sync=0,done_sync=0,gone_sync=0,req_sync=0;

 // Track table: {audio, first LBA, first LBA in the image, LBA of index 1,
 // LBA less image sector}. An LBA of a CUE sheet has 19 bits.
 (* ramstyle="M10K, no_rw_check" *) reg [76:0] table_ram[0:127];
 reg [76:0] entry=0;
 always @(posedge clk)entry<=table_ram[toc_addr];
 assign toc_data={entry[76],1'b0,entry[75:57],1'b0,entry[56:38],1'b0,entry[37:19],1'b0,entry[18:0]};
 assign media_raw=host_raw;assign media_last_track=tracks;assign media_leadout=host_leadout;

 // ------------------------------------------------------- drive side, clk
 localparam [1:0] C_IDLE=0,C_WORDS=1,C_DONE=2;
 reg [1:0] core=C_IDLE;reg [10:0] left=0;reg word_seen=0,bad_sector=0,drop=0;
 wire arrived=word_sync[1]!=word_seen,finished=done_sync[1]==req_toggle;
 (* ramstyle="MLAB, no_rw_check" *) reg [15:0] queue[0:15];
 reg [4:0] queue_in=0,queue_out=0;
 wire queued=queue_in!=queue_out,queue_full=queue_in==(queue_out^5'h10);
 // Every request gives one end, so the two toggles are equal at rest.
 assign sec_req_ready=core==C_IDLE&&finished&&!drive_reset;
 // After the end of the request a word that never came is a zero.
 assign sec_rd_valid=core==C_WORDS&&left!=0&&(queued||(finished&&!arrived));
 assign sec_rd_data=queued?queue[queue_out[3:0]]:16'h0000;
 assign sec_done_valid=core==C_DONE;assign sec_done_error=bad_sector;
 wire word_taken=sec_rd_valid&&(sec_rd_ready||drop);
 always @(posedge clk)if(arrived&&!queue_full)queue[queue_in[3:0]]<=host_word;
 always @(posedge clk)begin
  present_sync<={present_sync[0],host_present};word_sync<={word_sync[0],word_toggle};
  done_sync<={done_sync[0],done_toggle};word_seen<=word_sync[1];
  media_change<=0;
  if(arrived&&!queue_full)queue_in<=queue_in+1'b1;
  if(word_taken&&queued)queue_out<=queue_out+1'b1;
  if(core==C_IDLE)drop<=0;else if(drive_reset)drop<=1;
  case(core)
   C_IDLE:if(sec_req_valid&&sec_req_ready)begin
    req_lba<=sec_req_lba;left<=host_raw?11'd1176:11'd1024;core<=C_WORDS;
    // Without a disc there is nothing to ask for: zeros and the error.
    bad_sector<=!media_present;
    if(media_present)req_toggle<=!req_toggle;
   end else if(present_sync[1]!=media_present)begin
    media_present<=present_sync[1];media_change<=1;
   end
   C_WORDS:if(left==0)begin
    if(finished)begin bad_sector<=bad_sector||host_error;core<=C_DONE;end
   end else if(word_taken)begin
    left<=left-1'b1;if(!queued)bad_sector<=1;
   end
   default:if(sec_done_ready||drop)core<=C_IDLE;
  endcase
 end

 // ------------------------------------------------------- slots, clk_sys
 localparam [2:0] H_IDLE=0,H_ASK=1,H_XFER=2,H_CUE_END=3,H_ENTRY=4,H_DIVIDE=5,H_DISC=6;
 localparam [1:0] A_NONE=0,A_ISO=1,A_CUE=2;
 localparam integer TB=$clog2(HOST_TIMEOUT);
 reg [2:0] host=H_IDLE;reg [TB-1:0] timer=0;
 reg [1:0] mounted_q=0,mounted_event=0;reg ack_q=0,on_b=0,sheet=0,moved=0,late=0;
 reg [22:0] block=0;assign sd_lba={9'd0,block};
 // Slot A: what it holds, and its 2048-byte blocks or the bytes of the sheet
 // still to come.
 reg [1:0] a_kind=A_NONE;reg [19:0] a_count=0;
 wire a_large=|img_size[30:15];
 wire [1:0] a_new=|img_size[63:31]?A_NONE:a_large?(img_size[10:0]==0 ? A_ISO:A_NONE):img_size[14:0]!=0 ? A_CUE:A_NONE;
 // Slot B: size/16, which divided by 147 in place gives its sectors.
 reg [26:0] b_count=0;reg [7:0] b_rest=0;reg [4:0] b_step=0;reg b_fits=0,b_good=0;
 wire [8:0] b_next={b_rest,b_count[26]};wire b_take=b_next>=9'd147;
 // The byte of the sector that comes next; negative before its first one.
 reg signed [12:0] position=0;reg [7:0] low=0;
 // Sector n of a 2352-byte image starts at 16*(147*n). req_lba changes with
 // req_toggle, so the product is in its register one clock before the second
 // flip-flop of req_sync is read, and stays there for the whole sector.
 (* multstyle="dsp" *) reg [27:0] raw_units=0;
 always @(posedge clk_sys)raw_units<=req_lba*8'd147;
 wire [8:0] start=host_raw?{raw_units[4:0],4'd0}:9'd0;
 wire in_sector=!position[12]&&(host_raw?position[11:0]<12'd2352:!position[11]);
 wire sector_end=!position[12]&&(host_raw?position[11:0]>=12'd2352:position[11]);
 wire ack=on_b?sd_ack[1]:sd_ack[0];
 wire take=host==H_XFER&&ack&&sd_buff_wr&&!late;
 // 512 bytes later the position has the same low bits.
 wire [8:0] aligned=position[8:0]+(sheet?9'd0:start);
 wire whole=moved&&aligned==0;

 // ------------------------------------------------------------ CUE sheet
 wire sheet_byte=take&&sheet&&a_count!=0;
 wire sheet_end=host==H_CUE_END;                    // ends the last line
 wire [7:0] upper=sd_buff_dout>=8'h61&&sd_buff_dout<=8'h7a ? sd_buff_dout&8'hdf:sd_buff_dout;
 wire eol=sheet_end||sd_buff_dout==8'h0a||sd_buff_dout==8'h0d;
 wire space=sd_buff_dout==8'h20||sd_buff_dout==8'h09||sd_buff_dout==8'h00;
 wire digit=sd_buff_dout[7:4]==4'h3&&sd_buff_dout[3:0]<4'd10,colon=sd_buff_dout==8'h3a;
 wire step=sheet_byte||sheet_end;
 // The words of a sheet: a word still possible has its bit in same.
 localparam integer FILE=0,TRACK=1,INDEX=2,PREGAP=3,POSTGAP=4,AUDIO=5,MODE1=6,WORDS=7;
 reg [WORDS-1:0] same={WORDS{1'b1}};reg [3:0] length=0;
 function automatic [7:0] letter(input integer w,input [3:0] n);
  reg [79:0] t;
  begin
   case(w)
    FILE:t={"FILE",48'd0};TRACK:t={"TRACK",40'd0};INDEX:t={"INDEX",40'd0};PREGAP:t={"PREGAP",32'd0};
    POSTGAP:t={"POSTGAP",24'd0};AUDIO:t={"AUDIO",40'd0};default:t="MODE1/2352";
   endcase
   letter=n<4'd10 ? t[79-8*n -:8]:8'h00;
  end
 endfunction
 reg [WORDS-1:0] match,word_is;integer w;
 always @*for(w=0;w<WORDS;w=w+1)begin
  match[w]=letter(w,length)==upper;           // the next letter
  word_is[w]=same[w]&&letter(w,length)==0;    // the word is complete
 end
 // Numbers of two digits, and mm:ss:ff as frames: (mm*60+ss)*75+ff. All of
 // these are zero between words, so the first ':' leaves mm in seconds.
 reg [6:0] field=0;reg [12:0] seconds=0;reg [1:0] colons=0;reg number_bad=0;
 (* multstyle="dsp" *) wire [19:0] product=seconds*(colons[1]?7'd75:7'd60);
 wire [19:0] frames=product+field;
 wire time_good=colons==2'd2&&!number_bad;
 reg in_word=0;reg [1:0] place=0;               // 0 keyword, 1 and 2 arguments
 reg [PREGAP:TRACK] keyword=0;reg [6:0] argument=0;reg argument_good=0;
 reg sheet_bad=0,file_seen=0;
 // The track being described; its positions are LBAs of the disc.
 reg track_open=0,audio=0,has0=0,has1=0;
 reg [18:0] gaps=0,pregap=0,first=0,index1=0;
 wire [18:0] place_lba=frames[18:0]+gaps;
 wire word_end=step&&in_word&&(eol||space);
 wire new_track=word_end&&place==2'd2&&keyword[TRACK];
 wire table_we=(new_track&&track_open)||host==H_ENTRY;
 always @(posedge clk_sys)if(table_we)table_ram[tracks]<={audio,first-pregap,first,index1,gaps};
 // Arguments of the line once its last word has ended.
 wire [1:0] places=place+(in_word&&place!=2'd3 ? 2'd1:2'd0);
 wire line_short=((keyword[TRACK]||keyword[INDEX])&&places!=2'd3)||(keyword[PREGAP]&&places<2'd2)||
  (in_word&&place==0&&(word_is[TRACK]||word_is[INDEX]||word_is[PREGAP]));

 wire [20:0] sheet_leadout={1'b0,b_count[19:0]}+gaps;
 wire sheet_disc=!sheet_bad&&b_good&&!sheet_leadout[20]&&{2'b0,index1}<sheet_leadout;
 // The drive side has taken the last state.
 wire settled=gone_sync[1]==host_present;

 always @(posedge clk_sys)begin
  req_sync<={req_sync[0],req_toggle};gone_sync<={gone_sync[0],media_present};
  mounted_q<=img_mounted;ack_q<=ack;
  case(host)
   H_IDLE:begin
    timer<=0;moved<=0;sheet<=0;late<=0;
    if(req_sync[1]!=done_toggle)begin
     on_b<=host_raw;block<=host_raw?raw_units[27:5]:{1'b0,req_lba,2'b00};
     position<=-$signed({4'd0,start});sd_blk_cnt<=!host_raw ? 6'd3:start>9'd208 ? 6'd5:6'd4;sd_rd<=host_raw?2'b10:2'b01;host_error<=0;host<=H_ASK;
    end else if(mounted_event!=0&&settled)begin
     // The disc goes out before anything of it changes. An image in slot B
     // is no part of an ISO disc.
     if(host_present&&(mounted_event[0]||host_raw))host_present<=0;
     else if(mounted_event[0])begin
      mounted_event[0]<=0;host_raw<=a_kind==A_CUE;
      in_word<=0;same<={WORDS{1'b1}};length<=0;field<=0;seconds<=0;colons<=0;number_bad<=0;place<=0;keyword<=0;sheet_bad<=0;file_seen<=0;track_open<=0;
      audio<=0;gaps<=0;pregap<=0;first<=0;index1<=0;tracks<={6'd0,a_kind==A_ISO};
      on_b<=0;block<=0;position<=0;sd_blk_cnt<=0;
      if(a_kind==A_CUE)begin sheet<=1;sd_rd<=2'b01;host<=H_ASK;end
      else if(a_kind==A_ISO)host<=H_ENTRY;
     end else begin
      mounted_event[1]<=0;b_rest<=0;b_step<=0;b_good<=0;host<=H_DIVIDE;
     end
    end
   end
   H_ASK:begin
    timer<=timer+1'b1;
    if(ack)begin sd_rd<=0;moved<=0;host<=H_XFER;end
    else if(on_b?mounted_event[1]:mounted_event[0])begin
     sd_rd<=0;host<=H_IDLE;
     // Of a sheet nothing is left: the new image is taken next.
     if(!sheet&&!late)begin host_error<=1;done_toggle<=!done_toggle;end
    end else if(timer==TB'(HOST_TIMEOUT-1))begin
     // Also for a sector asked for while the late one waits. A sheet waits on.
     timer<=0;
     if(!sheet&&req_sync[1]!=done_toggle)begin late<=1;host_error<=1;done_toggle<=!done_toggle;end
    end
   end
   H_XFER:begin
    timer<=0;
    if(take)begin
     moved<=1;position<=position+1'b1;low<=sd_buff_dout;
     if(!sheet&&in_sector&&position[0])begin host_word<={sd_buff_dout,low};word_toggle<=!word_toggle;end
     if(sheet_byte)a_count<=a_count-1'b1;
    end
    if(ack_q&&!ack)begin
     if(late)host<=H_IDLE;
     else if(!sheet||!whole||a_count==0)begin
      if(sheet)begin if(!whole)sheet_bad<=1;host<=H_CUE_END;end
      else begin host_error<=!(whole&&sector_end);done_toggle<=!done_toggle;host<=H_IDLE;end
     end else begin block<=block+1'b1;sd_rd<=2'b01;host<=H_ASK;end
    end
   end
   H_CUE_END:host<=H_ENTRY;
   H_ENTRY:begin
    if(host_raw&&!(track_open&&has1))sheet_bad<=1;
    host<=H_DISC;
   end
   H_DIVIDE:begin
    b_count<={b_count[25:0],b_take};b_rest<=b_take?8'(b_next-9'd147):b_next[7:0];b_step<=b_step+1'b1;
    if(b_step==5'd26)begin
     b_good<=b_fits&&(b_take?b_next==9'd147:b_next==0)&&b_count[25:19]==0;
     host<=host_raw?H_DISC:H_IDLE;
    end
   end
   default:begin // H_DISC
    host<=H_IDLE;
    host_leadout<=host_raw?sheet_leadout[19:0]:a_count;
    host_present<=host_raw?sheet_disc:1'b1;
   end
  endcase

  // One byte of the sheet.
  if(step)begin
   if(eol||space)begin
    in_word<=0;same<={WORDS{1'b1}};length<=0;field<=0;seconds<=0;colons<=0;number_bad<=0;
    if(in_word)begin
     if(place!=2'd3)place<=place+1'b1;
     case(place)
      2'd0:begin
       keyword<=word_is[PREGAP:TRACK];
       if(word_is[FILE])begin file_seen<=1;if(file_seen)sheet_bad<=1;end
       if(word_is[POSTGAP])sheet_bad<=1;
      end
      2'd1:begin
       argument<=field;argument_good<=colons==0&&!number_bad;
       if(keyword[PREGAP])begin
        if(!track_open||has0||has1||!time_good)sheet_bad<=1;
        pregap<=frames[18:0];gaps<=place_lba;
       end
      end
      2'd2:begin
       if(keyword[TRACK])begin
        if(!argument_good||argument!=tracks+7'd1||!(word_is[AUDIO]||word_is[MODE1])||(track_open&&!has1))sheet_bad<=1;
        tracks<=tracks+7'd1;track_open<=1;audio<=word_is[AUDIO];has0<=0;has1<=0;pregap<=0;
       end
       if(keyword[INDEX])begin
        if(!track_open||!argument_good||!time_good)sheet_bad<=1;
        if(argument==0)begin has0<=1;first<=place_lba;end
        if(argument==7'd1)begin has1<=1;index1<=place_lba;if(!has0)first<=place_lba;end
       end
      end
      default:;
     endcase
    end
    if(eol)begin place<=0;keyword<=0;if(line_short)sheet_bad<=1;end
   end else begin
    in_word<=1;same<=same&match;
    if(length!=4'd15)length<=length+1'b1;
    if(digit)begin
     field<=field*4'd10+sd_buff_dout[3:0];if(field>=7'd10)number_bad<=1;
    end else if(colon)begin
     seconds<=frames[12:0];field<=0;
     if(colons[1])number_bad<=1;else colons<=colons+1'b1;
    end else number_bad<=1;
   end
  end

  // Mounts, last: a new one during any of the above is taken again.
  if(img_mounted[0]&&!mounted_q[0])begin
   mounted_event[0]<=1;a_kind<=a_new;a_count<=a_large?img_size[30:11]:{5'd0,img_size[14:0]};
  end
  if(img_mounted[1]&&!mounted_q[1])begin
   mounted_event[1]<=1;b_good<=0;b_count<=img_size[30:4];b_fits<=img_size[63:31]==0&&img_size[3:0]==0&&img_size[30:4]!=0;
  end
 end
endmodule
