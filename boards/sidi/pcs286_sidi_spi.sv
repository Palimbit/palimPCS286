// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). From pc2086_mist_spi of palimPC2086.
// Original MiST wire endpoint. Modes0/3; SCK clocks RX/TX directly.
// Only command facts are derived from the separately identified ARM firmware.
// The configuration text and the sector that goes back to the microcontroller
// come from one memory outside: memory_address 200h and up is the text.
// FEATURES: the reply to command 80h of the user select, after the byte 80h,
// most significant byte first; 0: no reply.
// The frames of the data select are answered from outside (data_*, on the
// receive clock): data_enable when a byte ends, data_first with its first
// byte, data_byte that byte, data_command the first byte of the frame and
// data_count the bytes before this one; data_reply is sent while the byte
// numbered data_count comes.
module pcs286_sidi_spi #(parameter integer CONF_LEN=1,parameter [31:0] FEATURES=0)(
 input wire clk,reset,sck,mosi,ss_data_n,ss_osd_n,ss_user_n,
 output wire miso,
 output wire rx_valid,input wire rx_ready,output wire [7:0] rx_data,
 output wire [1:0] rx_channel,output wire rx_sof,output wire frame_end,
 output wire overflow,
 input wire sector_read,sector_write,input wire [1:0] sector_unit,input wire [31:0] sector_lba,
 output wire [9:0] memory_address,input wire [8:0] memory_data,
 output wire memory_clock_enable,
 output wire data_clock,data_reset,data_enable,data_first,output wire [7:0] data_byte,data_command,output wire [10:0] data_count,
 input wire [7:0] data_reply
);
 wire sck_rx;
 pcs286_sidi_spi_clock rx_clock(.source(sck),.receive(sck_rx));
 /* verilator lint_off SYNCASYNCNET */ wire selected=!(ss_data_n && ss_osd_n && ss_user_n); /* verilator lint_on SYNCASYNCNET */ // the select line clears the receiver asynchronously (no SPI clock runs when it is released) and qualifies each byte on the clock
 wire [1:0] channel=!ss_user_n ? 2'd2:!ss_osd_n ? 2'd1:2'd0;
 /* verilator lint_off UNUSEDSIGNAL */ reg [2:0] bit_count;reg [7:0] shift,command;reg first; /* verilator lint_on UNUSEDSIGNAL */ // the last bit is taken from MOSI directly, so shift[7] is never read
 reg [10:0] byte_count;
 reg [5:0] wr_binary,wr_gray,rd_binary,rd_gray;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [5:0] rd_meta,rd_sync;
 /* verilator lint_off SYNCASYNCNET */ (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] sck_reset_pipe=2'b11; /* verilator lint_on SYNCASYNCNET */ // reset synchronizer: set asynchronously, released on the SPI clock; its output is in turn an asynchronous reset
 always @(posedge sck_rx or posedge reset)
  if(reset)sck_reset_pipe<=2'b11;else sck_reset_pipe<={sck_reset_pipe[0],1'b0};
 wire sck_reset=sck_reset_pipe[1];
 reg overflow_sck;
 reg [10:0] fifo[0:31];
 wire full=wr_gray=={~rd_sync[5:4],rd_sync[3:0]};
 wire [5:0] wr_next=wr_binary+1'b1;
 wire complete=selected && bit_count==7;
 // A single shared SCK and mutually exclusive selects are the board contract.
 always @(posedge sck_rx or posedge sck_reset)begin
  if(sck_reset)begin wr_binary<=0;wr_gray<=0;rd_meta<=0;rd_sync<=0;overflow_sck<=0;end
  else begin
   rd_meta<=rd_gray;rd_sync<=rd_meta;
   if(complete)begin
    if(full)overflow_sck<=1;
    else begin fifo[wr_binary[4:0]]<={channel,first,shift[6:0],mosi};wr_binary<=wr_next;wr_gray<=(wr_next>>1)^wr_next;end
   end
  end
 end
 always @(posedge sck_rx or posedge reset or negedge selected)begin
  if(reset || !selected)begin bit_count<=0;shift<=0;command<=0;first<=1;byte_count<=0;end
  else begin
   shift<={shift[6:0],mosi};bit_count<=bit_count+1'b1;
   if(bit_count==7)begin
    if(first)command<={shift[6:0],mosi};first<=0;
    if(byte_count!=2047)byte_count<=byte_count+1'b1;
   end
  end
 end
 // Pending request and LBA remain stable until the ARM completes one sector.
 // Synchronize the qualifier, then sample the held bundle once per GET_SDSTAT.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg read_meta,read_sync,write_meta,write_sync;
 reg request_read,request_write;reg [31:0] request_lba;reg [1:0] request_unit;
 always @(posedge sck_rx or posedge sck_reset)begin
  if(sck_reset)begin read_meta<=0;read_sync<=0;write_meta<=0;write_sync<=0;request_read<=0;request_write<=0;request_lba<=0;request_unit<=0;end
  else begin
   read_meta<=sector_read;read_sync<=read_meta;write_meta<=sector_write;write_sync<=write_meta;
   if(complete && first && channel==2 && {shift[6:0],mosi}==8'h16)begin
    request_read<=read_sync;request_write<=write_sync;request_lba<=sector_lba;request_unit<=sector_unit;
   end
  end
 end
 // Where the menu text is: a word of the memory and a bit of it.
 reg [8:0] text_word;reg [3:0] text_bit;
 reg [7:0] reply;
 always @*begin
  reply=0;
  if(first && channel==2)reply=8'ha4;
  else if(channel==2)case(command)
   8'h14:if(byte_count>=1 && byte_count<=11'(CONF_LEN))reply={1'b0,{7{memory_data[text_bit]}}};
   8'h16:case(byte_count)
    1:reply=8'h64 | {6'b0,request_write,request_read};
    2:reply={6'b0,request_unit};3:reply=request_lba[31:24];4:reply=request_lba[23:16];
    5:reply=request_lba[15:8];6:reply=request_lba[7:0];
    default:reply=0;
   endcase
   8'h18:if(byte_count>=1 && byte_count<=512 && request_write)reply=memory_data[7:0];
   8'h80:if(FEATURES!=0)case(byte_count)
    1:reply=8'h80;2:reply=FEATURES[31:24];3:reply=FEATURES[23:16];4:reply=FEATURES[15:8];5:reply=FEATURES[7:0];
    default:reply=0;
   endcase
   default:reply=0; // FEATS=0: virtual keyboard already implements typematic.
  endcase
  else if(channel==0)reply=data_reply;
 end
 reg tx_bit=1;
 always @(negedge sck or posedge reset or negedge selected)begin
  if(reset || !selected)tx_bit<=1;
  else tx_bit<=reply[7-bit_count];
 end
 // Direct launch register allows an IOE output register in the physical top.
 // The first probe MSB is one (A4); data/OSD discard their command-byte reply.
 // Rising capture / falling launch works with native ARM mode3 and mode0.
 assign miso=tx_bit;
 // On command completion address 0 is read, then one new byte per boundary:
 // of the sector in a frame of command 18h, of the text in any other.
 wire sector_frame=channel==2 &&
   ((first && {shift[6:0],mosi}==8'h18) || (!first && command==8'h18));
 // The text has 7 bits for each character, one after the other from bit 8 of
 // the first word: every bit sent after the first of a byte takes the next one.
 wire text_step=!first && bit_count!=0,text_next=text_step && text_bit==0;
 always @(posedge sck_rx or posedge reset or negedge selected)
  if(reset || !selected)begin text_word<=0;text_bit<=8;end
  else if(text_step)begin text_bit<=text_next ? 4'd8:text_bit-1'b1;if(text_next)text_word<=text_word+1'b1;end
 assign memory_address=sector_frame?{1'b0,byte_count[8:0]}:{1'b1,text_word+{8'b0,text_next}};
 assign memory_clock_enable=sector_frame||first?complete:text_next;
 assign data_clock=sck_rx;assign data_reset=sck_reset;assign data_enable=complete;assign data_first=first&&channel==0;
 assign data_byte={shift[6:0],mosi};assign data_command=command;assign data_count=byte_count;

 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [5:0] wr_meta,wr_sync;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg overflow_meta,overflow_sync;
 reg [10:0] head;reg head_valid,read_pending;
 wire empty=rd_gray==wr_sync;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg selected_meta,selected_sync;
 reg [2:0] quiet;
 reg active;
 wire boundary=head_valid && head[8] && active;
 assign frame_end=active && (boundary || (quiet==7 && !head_valid && !read_pending && empty));
 assign rx_valid=head_valid && !boundary;
 assign rx_channel=head[10:9];assign rx_sof=head[8];assign rx_data=head[7:0];
 assign overflow=overflow_sync;
 always @(posedge clk)begin
  if(reset)begin
   rd_binary<=0;rd_gray<=0;wr_meta<=0;wr_sync<=0;overflow_meta<=0;overflow_sync<=0;
   head<=0;head_valid<=0;read_pending<=0;selected_meta<=0;selected_sync<=0;quiet<=0;active<=0;
  end else begin
   wr_meta<=wr_gray;wr_sync<=wr_meta;overflow_meta<=overflow_sck;overflow_sync<=overflow_meta;
   selected_meta<=selected;selected_sync<=selected_meta;
   if(selected_sync)quiet<=0;else if(quiet!=7)quiet<=quiet+1'b1;
   if(!head_valid && !read_pending && !empty)begin head<=fifo[rd_binary[4:0]];read_pending<=1;end
   if(read_pending)begin head_valid<=1;read_pending<=0;end
   if(frame_end)active<=0;
   if(rx_valid && rx_ready)begin
    head_valid<=0;rd_binary<=rd_binary+1'b1;rd_gray<=((rd_binary+1'b1)>>1)^(rd_binary+1'b1);active<=1;
   end
  end
 end
endmodule

// The receive side of SCK on a global network, apart from the short branch
// that clocks the MISO output register.
module pcs286_sidi_spi_clock(input wire source,output wire receive);
 altclkctrl #(.clock_type("Global Clock"),.intended_device_family("Cyclone IV E")) receive_clock(
  .inclk({3'b0,source}),.clkselect(2'b0),.ena(1'b1),.outclk(receive));
endmodule
