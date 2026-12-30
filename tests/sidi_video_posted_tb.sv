// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_video_bus and pcs286_sidi_video_crossing with POST_WRITES, and a
// device in the dot clock that answers after random waits. Random memory and
// I/O reads and writes and main memory cycles. The device must see every
// cycle once, in order and whole; a read must give what was written before
// it; an I/O cycle must be answered after its end; a memory write with an
// error must be answered without it; main memory is not held by a write under
// way. +n, +seed, +dst_period (ps).
module sidi_video_posted_tb;
 integer n,seed,period,i,given=0,seen=0,early=0,beside=0,taken,quick=0;reg running=0;
 reg clk=0,vclk=0,up=0,reset=1;always #10.4 clk=!clk;
 initial begin if(!$value$plusargs("dst_period=%d",period))period=35308;forever #(period/2000.0) vclk=!vclk;end
 function integer r(input integer m);r=$unsigned($random(seed))%m;endfunction
 reg iv=0,iw=0,ix=0;reg [15:0] ip=0,id=0;wire ir,iq;wire [15:0] io;wire [1:0] ie;
 reg bv=0,bw=0;reg [1:0] bt=0;reg [23:0] bo=0;reg [7:0] bd=0;wire br,bq,be;wire [7:0] bx;
 wire rv,rq;wire hv,hi,hw,hr,hs,he;wire [19:0] ha;wire [7:0] hd,hx;
 pcs286_video_bus #(.POST_WRITES(1)) bus(.clk(clk),.reset(reset),.video_awake(1'b1),.io_valid(iv),.io_write(iw),.io_word(ix),.io_port(ip),.io_wdata(id),
  .io_ready(ir),.io_rsp_valid(iq),.io_rsp_ready(1'b1),.io_rdata(io),.io_error(ie),
  .backend_valid(bv),.backend_ready(br),.backend_write(bw),.backend_target(bt),.backend_offset(bo),.backend_wdata(bd),
  .backend_rsp_valid(bq),.backend_rsp_ready(1'b1),.backend_error(be),.backend_rdata(bx),
  .ram_valid(rv),.ram_ready(1'b1),.ram_write(),.ram_target(),.ram_offset(),.ram_wdata(),.ram_rsp_valid(rq),.ram_rsp_ready(),.ram_error(1'b0),.ram_rdata(8'h5a),
  .req_valid(hv),.req_io(hi),.req_write(hw),.req_addr(ha),.req_data(hd),.req_ready(hr),.rsp_valid(hs),.rsp_error(he),.rsp_data(hx),.idle());
 reg ram_q=0;always @(posedge clk)ram_q<=rv;assign rq=ram_q;
 wire mv,mi,mw;reg mr=0,ms=0,me=0;wire [19:0] ma;wire [7:0] md;reg [7:0] mx=0;
 pcs286_sidi_video_crossing #(.POST_WRITES(1)) crossing(.reset_n(up),.src_clk(clk),.dst_clk(vclk),
  .s_req_valid(hv),.s_req_io(hi),.s_req_write(hw),.s_req_addr(ha),.s_req_data(hd),.s_req_ready(hr),.s_rsp_valid(hs),.s_rsp_error(he),.s_rsp_data(hx),
  .m_req_valid(mv),.m_req_io(mi),.m_req_write(mw),.m_req_addr(ma),.m_req_data(md),.m_req_ready(mr),.m_rsp_valid(ms),.m_rsp_error(me),.m_rsp_data(mx),.src_up(),.dst_up());
 // What the device has to see, in order.
 reg [29:0] want[0:65535];reg [7:0] store[0:63],model[0:63];
 task expected(input a,w,input [19:0] at,input [7:0] d);begin want[given]={a,w,at,w?d:8'h00};given=given+1;end endtask
 // The answer of a memory write has no error from when it is given to the next cycle.
 reg posted=0,kept=0;always @(posedge clk)begin
  if(hv&&hr)begin posted<=!hi&&hw;kept<=0;end else if(hs)kept<=posted;
  if((hs&&posted||kept)&&he)begin $display("FAIL error in the answer of a write");$fatal(1);end
 end
 // Device: 32 places of memory and 32 ports. Memory at A0020h and up refuses.
 reg busy=0;integer left=0;reg [5:0] place=0;reg refuse=0,put=0;reg [7:0] value=0;
 always @(posedge vclk)begin
  ms<=0;mr<=!busy&&r(3)!=0;
  if(mv&&mr&&!busy)begin
   if(seen==given||{mi,mw,ma,mw?md:8'h00}!==want[seen])begin $display("FAIL cycle %0d: %b %b %h %h, want %h",seen,mi,mw,ma,md,want[seen]);$fatal(1);end
   seen=seen+1;busy<=1;mr<=0;left<=r(12);place<={mi,ma[4:0]};refuse<=!mi&&ma[5];put<=mw;value<=md;
  end else if(busy)begin
   if(left!=0)left<=left-1;
   else begin busy<=0;ms<=1;me<=refuse;mx<=refuse?8'hff:put?8'h00:store[place];if(put&&!refuse)store[place]<=value;end
  end
 end
 task port(input w,x,input [4:0] p,input [15:0] d);reg [15:0] e;begin
  @(negedge clk);iv=1;iw=w;ix=x;ip={11'h1e,p};id=d;
  expected(1,w,{4'b0,ip},d[7:0]);if(x)expected(1,w,{4'b0,ip}+1,d[15:8]);
  e={x?model[{1'b1,5'(p+1)}]:8'h00,model[{1'b1,p}]};
  #1;while(!ir)begin @(negedge clk);#1;end @(negedge clk);iv=0;#1;while(!iq)begin @(negedge clk);#1;end
  if(ie!=0||(!w&&io!==e))begin $display("FAIL port %h: %h want %h",ip,io,e);$fatal(1);end
  if(seen!=given)begin $display("FAIL port %h answered before its end",ip);$fatal(1);end
  if(w)begin model[{1'b1,p}]=d[7:0];if(x)model[{1'b1,5'(p+1)}]=d[15:8];end
 end endtask
 task memory(input w,input [5:0] p,input [7:0] d);reg bad;begin
  bad=p[5];@(negedge clk);bv=1;bw=w;taken=0;bt=2;bo=24'h0a0000+p;bd=d;expected(0,w,{4'ha,10'b0,p},d);
  #1;while(!br)begin @(negedge clk);#1;end @(negedge clk);bv=0;#1;while(!bq)begin @(negedge clk);#1;taken=taken+1;end
  if(w&&taken<2)quick=quick+1;
  if(w?be:(be!==bad||(!bad&&bx!==model[{1'b0,p[4:0]}])))begin $display("FAIL memory %b %h: %h error %b, want %h",w,p,bx,be,model[{1'b0,p[4:0]}]);$fatal(1);end
  if(w&&!bad)model[{1'b0,p[4:0]}]=d;
  if(w&&(seen!=given||busy))early=early+1;
 end endtask
 time t;
 task other;begin
  @(negedge clk);bv=1;bw=0;bt=0;bo=24'h1234;t=$time;#1;if(!br)begin $display("FAIL main memory held");$fatal(1);end
  @(negedge clk);bv=0;#1;if(!bq||bx!==8'h5a)begin $display("FAIL main memory answer");$fatal(1);end
  if(busy||seen!=given)beside=beside+1;
 end endtask
 initial begin
  if(!$value$plusargs("n=%d",n))n=20000;if(!$value$plusargs("seed=%d",seed))seed=1;
  for(i=0;i<64;i=i+1)begin store[i]=8'(i*5+1);model[i]=8'(i*5+1);end
  #200 up=1;#400 reset=0;running=1;
  for(i=0;i<n;i=i+1)case(r(8))
   0:port(1,0,5'(r(32)),16'(r(65536)));
   1:port(r(2),1,5'(r(31)),16'(r(65536)));
   2:port(0,0,5'(r(32)),0);
   3,4:memory(1,6'(r(32)),8'(r(256)));
   5:memory(1,6'(r(64)),8'(r(256)));
   6:memory(0,6'(r(16)==0?r(64):r(32)),0);
   7:other;
  endcase
  repeat(200)@(negedge clk);
  for(i=0;i<64;i=i+1)if(store[i]!==model[i])begin $display("FAIL place %h: %h want %h",i,store[i],model[i]);$fatal(1);end
  if(seen!=given||early<n/8||quick<n/4||beside<n/40)begin $display("FAIL %0d cycles of %0d, %0d writes answered early, %0d at once, %0d main memory cycles beside one",seen,given,early,quick,beside);$fatal(1);end
  $display("PASS posted writes: %0d cycles in order, %0d answered early, %0d main memory cycles beside one",seen,early,beside);$finish;
 end
 // No cycle lasts this long.
 integer still=0;reg [31:0] last=0;always @(posedge clk)begin last<=i;still<=i!=last?0:still+1;if(running&&still>5000)begin $display("FAIL no answer");$fatal(1);end end
endmodule
