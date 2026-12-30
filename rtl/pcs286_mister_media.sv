// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Native FDC byte/ATA word adapters.
// Reuses the PCS86 HPS worker/fabric, not its CPU, FDC or XTA controller.
// CPU-only resets never reset this service. HPS mounts retain epoch ownership.
`timescale 1ns/1ps
module pcs286_mister_media #(
 // The wait for the host, 1.5 s of the 28.320312 MHz of service_clk: longer than
 // the second in which the host serves nothing while an image is taken out with
 // its menu, shorter than the 2 s of the floppy controller.
 parameter TIMEOUT_CYCLES=42480468,
 // A disk that leaves drive A keeps the drive empty for this time, also when
 // another image takes its place at once: longer than the BIOS and DOS repeat
 // a command, or a file being copied would go on on the new disk. In clk.
 parameter integer SWAP_EMPTY_CLOCKS=0)(
 input wire clk,service_clk,reset_n,client_up,allow_writes,img_readonly,
 input wire [2:0] img_mounted,input wire [63:0] img_size,
 output wire [2:0] sd_rd,sd_wr,output wire [31:0] sd_lba,
 output wire [7:0] sd_buff_din,input wire [2:0] sd_ack,input wire sd_buff_wr,
 input wire [13:0] sd_buff_addr,input wire [7:0] sd_buff_dout,
 output wire fault,service_pending,
 output reg media_present=0,media_720=0,
 input wire media_valid,output wire media_ready,input wire [20:0] media_address,
 output wire media_rsp_valid,input wire media_rsp_ready,output reg [7:0] media_rdata=0,
 output wire media_error,
 // Drive A writes: the controller sends the 512 bytes of a sector in order;
 // the sector goes to the image when the last one arrives.
 input wire media_write,input wire [7:0] media_wdata,output reg media_writable=0,
 output reg hdd_present=0,hdd_40=0,output wire hdd_writable,
 input wire block_valid,output wire block_ready,input wire block_write,input wire [31:0] block_lba,
 output wire [7:0] block_read_index,input wire [15:0] block_read_data,
 output wire block_load_valid,output wire [7:0] block_load_index,output wire [15:0] block_load_data,
 output wire block_rsp_valid,input wire block_rsp_ready,output wire block_error,
 output wire nv_mount_valid,nv_mount_present,nv_mount_writable,output wire [31:0] nv_mount_epoch,
 input wire nv_req_valid,nv_req_write,nv_req_slot,input wire [31:0] nv_req_epoch,output wire nv_req_ready,
 input wire nv_write_valid,input wire [8:0] nv_write_index,input wire [7:0] nv_write_data,output wire nv_write_ready,
 output wire nv_rsp_valid,output wire [3:0] nv_rsp_error,input wire nv_rsp_ready,
 input wire [8:0] nv_read_addr,output wire [7:0] nv_read_data
);
 wire fm_valid,fm_drive,fm_present,fm_writable,xm_valid,xm_present,xm_writable;
 wire [31:0] fm_sectors,fm_epoch,xm_sectors,xm_epoch;
 reg [31:0] floppy_sectors=0,floppy_epoch=0,hdd_sectors=0,hdd_epoch=0;
 reg [31:0] f_request_epoch=0,h_request_epoch=0;
 wire fv,fr,fp,fa,xv,xw,xr,xwv,xwr,xp,xa;wire [3:0] ferr,xerr;
 wire pair_ready,pair_rsp,pair_write_ready;
 wire [3:0] pair_error;wire [7:0] pair_data;
 reg nv_owned=0;
 wire nv_select;
 wire fw,f_send;wire [8:0] f_send_index;
 wire [31:0] flba,xlba;wire [8:0] fra,xra,xwi;wire [7:0] frd,xrd,xwd;
 wire f_config_valid;wire [1:0] f_enabled,f_hd;
 wire image_fault;
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] fault_sync=0;
 always @(posedge service_clk)if(!reset_n)fault_sync<=0;else fault_sync<={fault_sync[0],image_fault};
 assign fault=fault_sync[1];
 pcs286_mister_images #(.TIMEOUT_CYCLES(TIMEOUT_CYCLES)) images(
  .clk(service_clk),.client_clk(clk),.reset_n(reset_n),.client_up(client_up),.img_readonly(img_readonly),
  .img_mounted(img_mounted),.img_size(img_size),.sd_rd(sd_rd),.sd_wr(sd_wr),.sd_buff_din(sd_buff_din),.sd_lba(sd_lba),
  .sd_ack(sd_ack),.sd_buff_addr(sd_buff_addr),.sd_buff_dout(sd_buff_dout),.sd_buff_wr(sd_buff_wr),.fault(image_fault),
  .f_req_valid(fv||nv_select),.f_req_write(nv_select?nv_req_write:fw),.f_req_unit(nv_select),
  .f_req_lba(nv_select?{31'b0,nv_req_slot}:flba),.f_req_epoch(nv_select?nv_req_epoch:f_request_epoch),.f_req_ready(pair_ready),
  .f_write_valid(nv_owned?nv_write_valid:f_send),.f_write_index(nv_owned?nv_write_index:f_send_index),.f_write_data(nv_owned?nv_write_data:media_rdata),.f_write_ready(pair_write_ready),
  .f_rsp_valid(pair_rsp),.f_rsp_error(pair_error),.f_rsp_ready(nv_owned?nv_rsp_ready:fa),
  .f_read_addr(nv_owned?nv_read_addr:fra),.f_read_data(pair_data),
  .f_mount_valid(fm_valid),.f_mount_drive(fm_drive),.f_mount_present(fm_present),.f_mount_writable(fm_writable),
  .f_mount_sectors(fm_sectors),.f_mount_epoch(fm_epoch),.f_config_valid(f_config_valid),.f_drive_enabled(f_enabled),.f_drive_high_density(f_hd),
  .x_req_valid(xv),.x_req_write(xw),.x_req_lba(xlba),.x_req_epoch(h_request_epoch),.x_req_ready(xr),
  .x_write_valid(xwv),.x_write_index(xwi),.x_write_data(xwd),.x_write_ready(xwr),
  .x_rsp_valid(xp),.x_rsp_error(xerr),.x_rsp_ready(xa),.x_read_addr(xra),.x_read_data(xrd),
  .x_mount_valid(xm_valid),.x_mount_present(xm_present),.x_mount_writable(xm_writable),.x_mount_sectors(xm_sectors),.x_mount_epoch(xm_epoch));
 // Drive C protection of the menu, looked at when each sector write starts.
 (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *) reg [1:0] allow_sync=0;
 always @(posedge clk)allow_sync<={allow_sync[0],allow_writes};
 reg hdd_image_writable=0;
 assign hdd_writable=hdd_image_writable&&allow_sync[1];
 // A fixed disk is not changed while the machine runs: once the guest has used
 // an image, another in its place gives errors until the machine is reset.
 reg hdd_used=0,hdd_lost=0;
 wire hdd_take=block_valid&&block_ready;
 always @(posedge clk)if(!reset_n||!client_up)begin hdd_used<=0;hdd_lost<=0;end else begin
  if(hdd_take&&hdd_present)hdd_used<=1;
  if(xm_valid)begin if(hdd_used||hdd_take)hdd_lost<=1;end
 end
 // The slots are announced again when the machine leaves its reset: only another
 // epoch is another floppy.
 wire floppy_new=fm_valid&&!fm_drive&&fm_epoch!=floppy_epoch;
 reg swap_pending=0,swap_present=0;reg [28:0] empty_left=0;
 always @(posedge clk)if(!reset_n)begin
  media_present<=0;media_720<=0;floppy_sectors<=0;floppy_epoch<=0;swap_pending<=0;swap_present<=0;empty_left<=0;
  hdd_present<=0;hdd_40<=0;hdd_image_writable<=0;hdd_sectors<=0;hdd_epoch<=0;media_writable<=0;
 end else begin
  // Every new floppy passes through one clock with no disk, so that a
  // swap of one image for another is an edge for the controller's change line.
  if(empty_left!=0)empty_left<=empty_left-1'b1;
  if(swap_pending&&empty_left==0)begin media_present<=swap_present;swap_pending<=0;end
  if(floppy_new)begin
   if(media_present)empty_left<=29'(SWAP_EMPTY_CLOCKS);
   media_present<=0;swap_pending<=1;swap_present<=fm_present&&(fm_sectors==1440||fm_sectors==2880);
   media_720<=fm_sectors==1440;floppy_sectors<=fm_sectors;floppy_epoch<=fm_epoch;
   media_writable<=fm_present&&fm_writable&&(fm_sectors==1440||fm_sectors==2880);
  end
  if(xm_valid)begin
   hdd_present<=xm_present&&(xm_sectors==41820||xm_sectors==83720);
   hdd_40<=xm_sectors==83720;hdd_image_writable<=xm_writable;
   hdd_sectors<=xm_sectors;hdd_epoch<=xm_epoch;
  end
 end
 localparam F_IDLE=0,F_REQ=1,F_WAIT=2,F_COPY_WAIT=3,F_COPY=4,F_RELEASE=5,F_BYTE=6,F_REPLY=7,F_WREQ=8,F_WLOAD=9,F_WSEND=10,F_WWAIT=11;
 reg [3:0] fs=F_IDLE;reg [20:0] f_address=0;
 // Bytes of the sector being written must arrive in order from offset 0.
 reg w_open=0;reg [8:0] w_next=0;reg [11:0] w_lba=0;
 reg [8:0] fi=0;reg f_bad=0,cache_valid=0;
 reg [11:0] cache_lba=0;reg [31:0] cache_epoch=0;
 (* ramstyle="M10K" *) reg [7:0] cache[0:511];
 wire f_changed=floppy_new||floppy_epoch!=f_request_epoch;
 assign media_ready=reset_n&&client_up&&fs==F_IDLE&&!nv_owned;
 // Reuse the reserved slot's existing sector mailbox and write/readback worker.
 // The real floppy gets priority when both consumers request an idle port.
 assign nv_select=nv_req_valid&&media_ready&&!media_valid;
 assign nv_req_ready=nv_select&&pair_ready;
 assign nv_write_ready=nv_owned&&pair_write_ready;
 assign nv_rsp_valid=nv_owned&&pair_rsp;
 assign nv_rsp_error=pair_error;
 assign nv_read_data=pair_data;
 assign nv_mount_valid=fm_valid&&fm_drive;
 assign nv_mount_present=fm_present;
 assign nv_mount_writable=fm_writable;
 assign nv_mount_epoch=fm_epoch;
 assign fr=pair_ready&&!nv_owned;
 assign fp=pair_rsp&&!nv_owned;
 assign ferr=pair_error;
 assign frd=pair_data;
 always @(posedge clk)begin
  if(!reset_n||!client_up)nv_owned<=0;
  else if(nv_req_valid&&nv_req_ready)nv_owned<=1;
  else if(nv_rsp_valid&&nv_rsp_ready)nv_owned<=0;
 end
 assign media_rsp_valid=reset_n&&client_up&&fs==F_REPLY;
 assign media_error=f_bad||f_changed;
 assign fv=(fs==F_REQ||fs==F_WREQ)&&client_up;assign fw=fs==F_WREQ;assign f_send=fs==F_WSEND;assign f_send_index=fi;assign flba={20'b0,f_address[20:9]};assign fra=fi;
 assign fa=fs==F_RELEASE&&client_up;
 // One write port and one registered read port, so the sector stays in block RAM.
 wire accept=fs==F_IDLE&&media_valid&&media_ready;
 wire in_range=media_present&&{20'b0,media_address[20:9]}<floppy_sectors;
 wire w_ordered=media_address[8:0]==0||(w_open&&media_address[8:0]==w_next&&media_address[20:9]==w_lba);
 wire w_take=accept&&media_write&&in_range&&media_writable&&w_ordered;
 wire cache_we=fs==F_COPY||w_take;
 wire [8:0] cache_wa=fs==F_COPY?fi:media_address[8:0];
 wire [7:0] cache_wd=fs==F_COPY?frd:media_wdata;
 always @(posedge clk)begin
  if(cache_we)cache[cache_wa]<=cache_wd;
  if(fs==F_BYTE||fs==F_WLOAD)media_rdata<=cache[fs==F_WLOAD?fi:f_address[8:0]];
 end
 always @(posedge clk)begin
  if(!reset_n||!client_up)begin fs<=F_IDLE;cache_valid<=0;f_address<=0;fi<=0;f_bad<=0;f_request_epoch<=0;w_open<=0;w_next<=0;w_lba<=0;end
  else begin
   if(floppy_new)begin cache_valid<=0;w_open<=0;end
   case(fs)
    F_IDLE:if(media_valid&&media_ready)begin
     f_address<=media_address;f_request_epoch<=floppy_epoch;f_bad<=0;
     if(media_write)begin
      cache_valid<=0;w_open<=0;
      if(!w_take)begin f_bad<=1;fs<=F_REPLY;end
      else if(media_address[8:0]==511)fs<=F_WREQ;
      else begin w_open<=1;w_next<=media_address[8:0]+1'b1;w_lba<=media_address[20:9];fs<=F_REPLY;end
     end
     else if(!in_range)begin f_bad<=1;fs<=F_REPLY;end
     else if(cache_valid&&cache_lba==media_address[20:9]&&cache_epoch==floppy_epoch&&!floppy_new)fs<=F_BYTE;
     else fs<=F_REQ;
    end
    F_REQ:if(fr)fs<=F_WAIT;
    F_WAIT:if(fp)begin fi<=0;f_bad<=ferr!=0||f_changed;fs<=(ferr!=0||f_changed)?F_RELEASE:F_COPY_WAIT;end
    F_COPY_WAIT:fs<=F_COPY;
    F_COPY:begin
     if(fi==511)begin cache_valid<=!f_changed;cache_lba<=f_address[20:9];cache_epoch<=f_request_epoch;fs<=F_RELEASE;end
     else begin fi<=fi+1'b1;fs<=F_COPY_WAIT;end
    end
    F_RELEASE:begin f_bad<=f_bad||f_changed;fs<=F_BYTE;end
    F_BYTE:fs<=F_REPLY;
    F_REPLY:if(media_rsp_ready)fs<=F_IDLE;
    // Sector write: request, 512 bytes from the cache, then the image's reply.
    F_WREQ:if(fr)begin fi<=0;fs<=F_WLOAD;end
    F_WLOAD:fs<=F_WSEND;
    F_WSEND:if(pair_write_ready)begin
     if(fi==511)fs<=F_WWAIT;else begin fi<=fi+1'b1;fs<=F_WLOAD;end
    end
    F_WWAIT:if(fp)begin
     f_bad<=ferr!=0||f_changed;
     // What was written is what the cache holds.
     cache_valid<=ferr==0&&!f_changed;cache_lba<=f_address[20:9];cache_epoch<=f_request_epoch;fs<=F_RELEASE;
    end
    default:fs<=F_IDLE;
   endcase
  end
 end
 localparam H_IDLE=0,H_REQ=1,H_UPLOAD_WAIT=2,H_UPLOAD=3,H_WAIT=4,H_COPY_WAIT=5,H_COPY=6,H_RELEASE=7,H_REPLY=8;
 reg [3:0] hs=H_IDLE;reg [31:0] h_lba=0;reg h_write=0,h_bad=0;
 reg [8:0] hi=0;reg [7:0] low_byte=0;
 wire h_changed=xm_valid||hdd_epoch!=h_request_epoch;
 assign block_ready=reset_n&&client_up&&hs==H_IDLE;
 assign block_rsp_valid=reset_n&&client_up&&hs==H_REPLY;
 assign block_error=h_bad||h_changed;
 assign block_read_index=hi[8:1];
 assign block_load_valid=reset_n&&client_up&&hs==H_COPY&&hi[0]&&!h_changed;
 assign block_load_index=hi[8:1];assign block_load_data={xrd,low_byte};
 assign xv=hs==H_REQ&&client_up;assign xw=h_write;assign xlba=h_lba;
 assign xwv=hs==H_UPLOAD&&client_up;assign xwi=hi;assign xwd=hi[0]?block_read_data[15:8]:block_read_data[7:0];
 assign xra=hi;assign xa=hs==H_RELEASE&&client_up;
 assign service_pending=fs!=F_IDLE||hs!=H_IDLE;
 always @(posedge clk)begin
  if(!reset_n||!client_up)begin hs<=H_IDLE;h_lba<=0;h_request_epoch<=0;h_write<=0;h_bad<=0;hi<=0;low_byte<=0;end
  else case(hs)
   H_IDLE:if(block_valid&&block_ready)begin
    h_lba<=block_lba;h_write<=block_write;h_request_epoch<=hdd_epoch;hi<=0;h_bad<=0;
    if(!hdd_present||hdd_lost||block_lba>=hdd_sectors||(block_write&&!hdd_writable))begin h_bad<=1;hs<=H_REPLY;end
    else hs<=H_REQ;
   end
   H_REQ:if(xr)hs<=h_write?H_UPLOAD_WAIT:H_WAIT;
   H_UPLOAD_WAIT:hs<=H_UPLOAD;
   H_UPLOAD:if(xwr)begin if(hi==511)hs<=H_WAIT;else begin hi<=hi+1'b1;hs<=H_UPLOAD_WAIT;end end
   H_WAIT:if(xp)begin hi<=0;h_bad<=xerr!=0||h_changed;hs<=h_write||xerr!=0||h_changed?H_RELEASE:H_COPY_WAIT;end
   H_COPY_WAIT:hs<=H_COPY;
   H_COPY:begin
    low_byte<=xrd;
    if(hi==511)hs<=H_RELEASE;else begin hi<=hi+1'b1;hs<=H_COPY_WAIT;end
   end
   H_RELEASE:begin h_bad<=h_bad||h_changed;hs<=H_REPLY;end
   H_REPLY:if(block_rsp_ready)hs<=H_IDLE;
  endcase
 end
endmodule
