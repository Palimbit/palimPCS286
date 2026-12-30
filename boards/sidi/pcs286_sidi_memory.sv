// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// The 16-bit SDRAM of the SiDi as main memory, BIOS and video memory.
//
// Everything runs in clk (48 MHz); one transaction at a time:
// - reads are aligned bursts of eight words, writes are single words;
// - main memory and BIOS go through a direct-mapped cache of 16-byte
//   lines in block RAM. A hit answers in the clock after the request. Writes
//   go through. A word at an even address goes in one request;
// - the scan-out fetch (sixteen bytes) and the PVGA1A host cycles come from
//   video_clk; only their request and done signals are synchronised. The
//   scan-out address stays on the chip's output until ready. A host cycle is
//   copied: a write is answered then, and the next one waits for its end. A
//   read of the address of the last read, with no write between, is answered
//   from it. Of a write only the words with a plane to write go out;
// - when the scan-out has asked for nine groups of sixteen bytes in a row, the next
//   sixteen are read before it asks for them (640x400 in 256 colours takes
//   sixteen bytes every sixteen dots). A host write to them reads them again;
// - the audio of a disc has a ring of 32 KB (pcs286_sidi_cdda).
// Word addresses: 000000h main memory (16 MB), 800000h video memory (planes
// 1-0 at the even word, 3-2 at the odd one), C00000h disc audio, D00000h
// expanded memory (2 MB), FF0000h BIOS.
`timescale 1ns/1ps
module pcs286_sidi_memory #(parameter integer INDEX_BITS=8)(
 input wire clk,reset_n,video_clk,video_reset_n,flush,output wire initialized,
 // BIOS download, before the machine runs.
 input wire load_valid,output wire load_ready,input wire [15:0] load_word,load_data,
 // Main memory (target 0), BIOS (target 1) and expanded memory (target 3), one
 // byte or a word.
 input wire req_valid,output wire req_ready,input wire req_write,input wire [1:0] req_target,
 input wire [23:0] req_offset,input wire [7:0] req_data,
 output wire rsp_valid,input wire rsp_ready,output wire rsp_error,output wire [7:0] rsp_data,
 // With req_word, at an even address, the second byte.
 input wire req_word,input wire [7:0] req_data_high,output wire [7:0] rsp_data_high,
 // PVGA1A host cycles, four planes, video_clk.
 input wire host_valid,host_write,input wire [15:0] host_addr,input wire [31:0] host_wdata,input wire [3:0] host_mask,
 output wire host_ready,output reg host_rsp=0,output wire [31:0] host_rdata,
 // Scan-out: four consecutive addresses of four planes, video_clk.
 input wire scan_valid,input wire [15:0] scan_addr,output wire scan_ready,output reg scan_rsp=0,output reg [127:0] scan_data,
 output wire idle,
 // Disc audio, clk: a word to the ring, a pair of words from it.
 input wire disc_put,output wire disc_put_ready,input wire [13:0] disc_put_at,input wire [15:0] disc_put_data,
 input wire disc_take,output wire disc_take_ready,input wire [12:0] disc_take_at,output wire disc_valid,disc_right,output wire [15:0] disc_data,
 output wire [12:0] dram_addr,output wire [1:0] dram_ba,dram_dqm,
 output wire dram_cke,dram_cs_n,dram_ras_n,dram_cas_n,dram_we_n,inout wire [15:0] dram_dq);
 // ---- Crossings: a request level in, a done level back until it falls.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] host_in=0,scan_in=0,host_back=0,scan_back=0;
 reg host_done=0,scan_done=0,host_ask=0,scan_ask=0;
 // The host cycle under way or, when host_free, the last one.
 reg slot_write=0,slot_read=0;reg [15:0] slot_addr=0;reg [31:0] slot_data=0;reg [3:0] slot_mask=0;
 wire host_free=host_ask==host_back[1];
 wire host_held=slot_read&&slot_addr==host_addr;
 always @(posedge video_clk)
  if(!video_reset_n)begin host_ask<=0;scan_ask<=0;host_back<=0;scan_back<=0;host_rsp<=0;scan_rsp<=0;slot_read<=0;end
  else begin
   host_back<={host_back[0],host_done};scan_back<={scan_back[0],scan_done};
   if(host_valid&&host_free&&(host_write||!host_held))begin
    host_ask<=!host_ask;slot_write<=host_write;slot_read<=!host_write;
    slot_addr<=host_addr;slot_data<=host_wdata;slot_mask<=host_mask;
   end
   scan_ask<=scan_valid&&!scan_back[1]&&!scan_rsp||scan_ask&&!scan_back[1];
   host_rsp<=host_ready&&host_valid;scan_rsp<=scan_ready&&scan_valid;
  end
 assign host_ready=host_free&&(host_write||host_held);assign scan_ready=scan_ask&&scan_back[1];
 always @(posedge clk)begin host_in<={host_in[0],host_ask};scan_in<={scan_in[0],scan_ask};end
 wire host_wants=host_in[1]!=host_done;
 // Scan-out: scan_data holds the group ahead when have is set. In a row, that
 // group is read once the one before is no longer on scan_data: the other side
 // copies it five video_clk after scan_done at most, and the first word of a
 // read comes five clk after its start.
 reg [13:0] ahead=0;reg have=0;reg [3:0] row=0;reg [2:0] keep=0;
 wire scan_ask_in=scan_in[1]&&!scan_done,next_one=scan_addr[15:2]==ahead;
 // Eight groups in a row and more: a character of text is up to eight groups.
 wire in_row=row[3];
 wire scan_answer=scan_ask_in&&have&&next_one;
 wire scan_wants=scan_ask_in?!(have&&next_one):in_row&&!have&&keep==0;
 wire [13:0] scan_group=scan_ask_in?scan_addr[15:2]:ahead;
 // The owner of the SDRAM.
 localparam [2:0] LOAD=0,POST=1,FILL=2,SCAN=3,HOST=4,DISC_PUT=5,DISC_TAKE=6;
 reg [2:0] owner=LOAD;reg busy=0,high=0,scan_last=0;reg [1:0] disc_pair=0;reg [31:0] host_q=0;
 wire ready,done,read_valid;wire [2:0] read_index;
 // ---- Cache.
 localparam integer TAG_BITS=21-INDEX_BITS;
 localparam [1:0] C_IDLE=0,C_LOOKUP=1,C_FILL=2,C_REPLY=3;
 reg [1:0] state=C_IDLE;reg [INDEX_BITS:0] sweep=0;
 reg [24:0] saved=0;reg saved_write=0,saved_word=0,bad=0;reg [15:0] saved_data=0;
 wire invalid=req_target==2||(req_target==1&&(req_write||req_offset>=24'h20000));
 wire [24:0] physical=req_target==1?25'h1fe0000+{1'b0,req_offset}:req_target==3?{4'b1101,req_offset[20:0]}:{1'b0,req_offset};
 reg [7:0] lane0[0:(8<<INDEX_BITS)-1],lane1[0:(8<<INDEX_BITS)-1];reg [7:0] q0,q1;
 reg [TAG_BITS:0] tags[0:(1<<INDEX_BITS)-1];reg [TAG_BITS:0] tag_q;
 wire accept=req_valid&&req_ready;
 wire hit=tag_q=={1'b1,saved[24:4+INDEX_BITS]};
 wire fill_word,fill_last;wire [2:0] fill_index;wire [15:0] read_data;
 wire update=state==C_LOOKUP&&saved_write&&hit&&!bad;
 wire [INDEX_BITS+2:0] write_at={saved[4+:INDEX_BITS],fill_word?fill_index:saved[3:1]};
 wire [INDEX_BITS+2:0] read_at=state==C_IDLE?physical[INDEX_BITS+3:1]:saved[INDEX_BITS+3:1];
 always @(posedge clk)begin
  if(fill_word||update&&!saved[0])lane0[write_at]<=fill_word?read_data[7:0]:saved_data[7:0];
  if(fill_word||update&&(saved[0]||saved_word))lane1[write_at]<=fill_word?read_data[15:8]:saved_data[15:8];
  q0<=lane0[read_at];q1<=lane1[read_at];
  if(!sweep[INDEX_BITS]||fill_last)tags[sweep[INDEX_BITS]?saved[4+:INDEX_BITS]:sweep[INDEX_BITS-1:0]]<=sweep[INDEX_BITS]?{1'b1,saved[24:4+INDEX_BITS]}:{TAG_BITS+1{1'b0}};
  tag_q<=tags[read_at[INDEX_BITS+2:3]];
 end
 // One write waits here.
 reg post=0;reg [1:0] post_mask=3;reg [23:0] post_word=0;reg [15:0] post_data=0;
 wire post_go;
 assign req_ready=state==C_IDLE&&sweep[INDEX_BITS]&&(!req_write||!post);
 assign rsp_valid=state==C_LOOKUP&&(saved_write||bad||hit)||state==C_REPLY;
 assign rsp_error=bad;assign rsp_data=saved_write||bad?8'h00:saved[0]?q1:q0;assign rsp_data_high=saved_write||bad?8'h00:q1;
 always @(posedge clk)
  if(!reset_n||flush)begin state<=C_IDLE;sweep<=0;post<=0;bad<=0;saved_write<=0;end
  else begin
   if(!sweep[INDEX_BITS])sweep<=sweep+1'b1;
   if(post_go)post<=0;
   if(accept)begin
    saved<=physical;saved_write<=req_write;saved_word<=req_word;saved_data<={req_word?req_data_high:req_data,req_data};bad<=invalid;state<=C_LOOKUP;
    if(req_write&&!invalid)begin
     post<=1;post_word<=physical[24:1];
     post_mask<=req_word?2'b00:physical[0]?2'b01:2'b10;post_data<={req_word?req_data_high:req_data,req_data};
    end
   end
   if(state==C_LOOKUP)state<=saved_write||bad||hit?(rsp_ready?C_IDLE:C_REPLY):C_FILL;
   // done follows the last word: the tag and the line read back are the new ones.
   if(state==C_FILL&&busy&&owner==FILL&&done)state<=C_LOOKUP;
   if(state==C_REPLY&&rsp_ready)state<=C_IDLE;
  end
 // ---- One owner of the SDRAM at a time.
 wire fill_wants=state==C_FILL&&!post,post_wants=post;
 wire others=fill_wants||post_wants||host_wants||disc_put||disc_take;
 wire [2:0] pick=load_valid?LOAD:scan_wants&&!(scan_last&&others)?SCAN:disc_put?DISC_PUT:disc_take?DISC_TAKE:post_wants?POST:fill_wants?FILL:HOST;
 wire request=!busy&&(load_valid||scan_wants||others);
 wire issue=request&&ready;
 wire [23:0] planes={7'b1000000,pick==SCAN?{scan_group,2'b0}:slot_addr,1'b0};
 wire engine_write=pick==LOAD||pick==POST||pick==DISC_PUT||pick==HOST&&slot_write;
 // Planes 3-2 after planes 1-0, or alone.
 wire upper=high||slot_mask[1:0]==0;
 assign load_ready=issue&&pick==LOAD;assign post_go=issue&&pick==POST;
 assign disc_put_ready=issue&&pick==DISC_PUT;assign disc_take_ready=issue&&pick==DISC_TAKE;
 assign disc_valid=busy&&owner==DISC_TAKE&&read_valid&&read_index[2:1]==disc_pair;assign disc_right=read_index[0];assign disc_data=read_data;
 assign fill_word=busy&&owner==FILL&&read_valid;assign fill_index=read_index;assign fill_last=fill_word&&read_index==7;
 assign host_rdata=host_q;assign idle=!busy&&!host_wants&&!scan_ask_in;
 pcs286_mister_sdram96 #(.CLOCK_MHZ(48),.CAS(2),.READ_CAPTURE(2),.XS_DS_PINS(0)) engine(.clk(clk),.reset_n(reset_n),
  .request(request),.write(engine_write),
  .word_address(pick==LOAD?{8'hff,load_word}:pick==POST?post_word:pick==FILL?{saved[24:4],3'b0}:
   pick==DISC_PUT?{10'h300,disc_put_at}:pick==DISC_TAKE?{10'h300,disc_take_at[12:2],3'b0}:
   engine_write?{planes[23:1],upper}:{planes[23:3],3'b0}),
  .write_data(pick==LOAD?load_data:pick==POST?post_data:pick==DISC_PUT?disc_put_data:upper?slot_data[31:16]:slot_data[15:0]),
  .byte_mask(pick==POST?post_mask:pick==HOST&&slot_write?~(upper?slot_mask[3:2]:slot_mask[1:0]):2'b00),
  .ready(ready),.initialized(initialized),.done(done),.read_valid(read_valid),.read_index(read_index),.read_data(read_data),
  .dram_addr(dram_addr),.dram_ba(dram_ba),.dram_dqm(dram_dqm),.dram_cke(dram_cke),.dram_cs_n(dram_cs_n),
  .dram_ras_n(dram_ras_n),.dram_cas_n(dram_cas_n),.dram_we_n(dram_we_n),.dram_dq(dram_dq));
 always @(posedge clk)
  if(!reset_n)begin busy<=0;owner<=LOAD;high<=0;scan_last<=0;host_done<=0;scan_done<=0;have<=0;row<=0;keep<=0;end
  else begin
   if(!scan_in[1])scan_done<=0;
   if(keep!=0)keep<=keep-1'b1;
   if(issue&&pick==SCAN)begin ahead<=scan_group;if(scan_ask_in)row<=!next_one?4'd0:in_row?row:row+1'b1;have<=0;end
   if(issue&&pick==HOST&&slot_write&&slot_addr[15:2]==ahead)have<=0;
   if(scan_answer)begin scan_done<=1;have<=0;ahead<=ahead+1'b1;keep<=5;end
   if(issue)begin busy<=1;disc_pair<=disc_take_at[1:0];owner<=pick;scan_last<=pick==SCAN;end
   if(read_valid&&owner==SCAN)scan_data<={read_data,scan_data[127:16]};
   if(read_valid&&owner==HOST&&read_index[2:1]==slot_addr[1:0])host_q<={read_data,host_q[31:16]};
   if(done)begin
    busy<=0;
    if(owner==SCAN)have<=1;
    if(owner==HOST)begin if(slot_write&&!upper&&slot_mask[3:2]!=0)high<=1;else begin high<=0;host_done<=!host_done;end end
   end
  end
endmodule
