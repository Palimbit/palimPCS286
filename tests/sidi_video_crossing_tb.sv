// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// pcs286_sidi_video_crossing against pcs86_bios_transaction_cdc with the same
// requester (which keeps its cycle until the answer, as pcs286_video_bus
// does), the same answers after random waits, unrelated clocks and resets in
// the middle of a cycle. Every output must be equal in each clock of its
// side: the request while it is offered, the answer when it is given.
// +cycles, +seed, +dst_period (in ps).
module sidi_video_crossing_tb;
 integer seed,cycles,dst_period,n=0,done=0,resets=0;
 reg src_clk=0,dst_clk=0,reset_n=0;always #10417 src_clk=!src_clk;
 initial begin if(!$value$plusargs("dst_period=%d",dst_period))dst_period=35308;forever #(dst_period/2) dst_clk=!dst_clk;end
 function integer r(input integer m);begin r=$urandom(seed)%m;end endfunction
 reg valid=0,io=0,write=0;reg [19:0] addr=0;reg [7:0] data=0;reg waiting=0;
 reg m_ready=0,later=0,m_err=0,same=0;reg [7:0] m_data=0;
 wire ready,rsp,err,mv,mio,mw,up_s,up_d;wire [7:0] rd,md;wire [19:0] ma;
 wire r_ready,r_rsp,r_err,r_mv,r_mio,r_mw,r_up_s,r_up_d;wire [15:0] r_rd,r_md;wire [19:0] r_ma;
 // The answer may come in the clock of the request.
 wire m_rsp=later||(same&&r_mv&&m_ready);
 pcs286_sidi_video_crossing dut(.reset_n(reset_n),.src_clk(src_clk),.dst_clk(dst_clk),
  .s_req_valid(valid),.s_req_io(io),.s_req_write(write),.s_req_addr(addr),.s_req_data(data),
  .s_req_ready(ready),.s_rsp_valid(rsp),.s_rsp_error(err),.s_rsp_data(rd),
  .m_req_valid(mv),.m_req_io(mio),.m_req_write(mw),.m_req_addr(ma),.m_req_data(md),
  .m_req_ready(m_ready),.m_rsp_valid(m_rsp),.m_rsp_error(m_err),.m_rsp_data(m_data),.src_up(up_s),.dst_up(up_d));
 pcs86_bios_transaction_cdc reference(.reset_n(reset_n),.src_clk(src_clk),.dst_clk(dst_clk),
  .s_req_valid(valid),.s_req_io(io),.s_req_write(write),.s_req_inta(1'b0),.s_req_addr(addr),.s_req_data({8'b0,data}),.s_req_be(2'b01),
  .s_req_ready(r_ready),.s_rsp_valid(r_rsp),.s_rsp_error(r_err),.s_rsp_data(r_rd),
  .m_req_valid(r_mv),.m_req_io(r_mio),.m_req_write(r_mw),.m_req_inta(),.m_req_addr(r_ma),.m_req_data(r_md),.m_req_be(),
  .m_req_ready(m_ready),.m_rsp_valid(m_rsp),.m_rsp_error(m_err),.m_rsp_data({8'b0,m_data}),.src_up(r_up_s),.dst_up(r_up_d));
 initial begin
  if(!$value$plusargs("seed=%d",seed))seed=1;
  if(!$value$plusargs("cycles=%d",cycles))cycles=300000;
  #100000 reset_n=1;
 end
 // A reset now and then, at any time.
 always begin #(40000000+r(400000000));reset_n=0;resets=resets+1;#(20000+r(200000));reset_n=1;end
 always @(negedge reset_n)begin valid<=0;waiting<=0;end
 always @(posedge src_clk)begin
  n<=n+1;
  if({ready,rsp,up_s}!=={r_ready,r_rsp,r_up_s}||(rsp&&{err,rd}!=={r_err,r_rd[7:0]}))begin
   $display("FAIL system side, clock %0d: %b %b %h, reference %b %b %h",n,ready,rsp,{err,rd},r_ready,r_rsp,{r_err,r_rd[7:0]});$fatal(1);end
  if(reset_n)begin
   if(valid&&ready)begin valid<=0;waiting<=1;end
   else if(!valid&&!waiting&&r(3)==0)begin valid<=1;io<=r(2);write<=r(2);addr<=r(1<<20);data<=r(256);end
   if(rsp)begin waiting<=0;done<=done+1;end
  end
  if(n==cycles)begin
   if(done<cycles/40||resets<3)begin $display("FAIL too little traffic: %0d cycles, %0d resets",done,resets);$fatal(1);end
   $display("PASS %0d clocks, %0d cycles, %0d resets",n,done,resets);$finish;
  end
 end
 integer wait_=0;
 always @(posedge dst_clk)begin
  if({mv,up_d}!=={r_mv,r_up_d}||(mv&&{mio,mw,ma,md}!=={r_mio,r_mw,r_ma,r_md[7:0]}))begin
   $display("FAIL dot side, clock %0d: %b %h, reference %b %h",n,mv,{mio,mw,ma,md},r_mv,{r_mio,r_mw,r_ma,r_md[7:0]});$fatal(1);end
  m_ready<=r(3)!=0;later<=0;same<=r(4)==0;
  if(m_rsp)begin m_err<=r(20)==0;m_data<=r(256);end
  if(r_mv&&m_ready&&!same)wait_<=1+r(5);
  else if(wait_>1)wait_<=wait_-1;
  else if(wait_==1)begin wait_<=0;later<=1;end
  if(!reset_n)wait_<=0;
 end
endmodule
