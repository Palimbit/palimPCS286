// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Drives one JTOPL2 with a register stream and writes hashes of its outputs,
// clock by clock and sample by sample (tools/test_jtopl_compact.py).
`timescale 1ns/1ps
module jtopl_compact_tb;
 reg clk=0; always #10 clk=~clk;
 integer mode=4, n=0, chunk=0, samples=0, out, i;
 reg [1023:0] stim_file, out_file;
 reg [31:0] stim[0:262143];
 reg [25:0] phase=0; wire [26:0] np={1'b0,phase}+27'd3579545;
 integer div=0;
 wire cen = mode==0 ? np>=27'd48000000 : div==0;
 reg rst=1, addr=0, wr=0, compare=0, bad=0; reg [7:0] din=0;
 wire issue=wr && cen;
 wire [7:0] dout; wire irq_n, sample; wire signed [15:0] snd;
`ifdef PATCHED
 jtopl2 #(.COMPACT(`PATCHED)) dut
`else
 jtopl2 dut
`endif
 (.rst(rst),.clk(clk),.cen(cen),.din(din),.addr(addr),.cs_n(!issue),.wr_n(!issue),.dout(dout),.irq_n(irq_n),.snd(snd),.sample(sample));
 integer pc=0, hold=0;
 reg [63:0] h=0, hs=0;
 wire [31:0] w=stim[pc];
 reg sample_q=0; integer peak=0;
 initial begin
  if(!$value$plusargs("stim=%s",stim_file)) $finish;
  if(!$value$plusargs("out=%s",out_file)) $finish;
  if(!$value$plusargs("mode=%d",mode)) mode=4;
  $readmemh(stim_file,stim);
  out=$fopen(out_file,"w");
  hold=stim[0][31:16];
 end
 always @(posedge clk) begin
  phase<=cen && mode==0 ? np-27'd48000000 : np[25:0];
  div<=div>=mode-1 ? 0 : div+1;
  if(cen) begin
   if(wr) wr<=0;
   if(hold!=0) hold<=hold-1;
   else begin
    case(w[15:12])
     0: begin wr<=1; addr<=w[8]; din<=w[7:0]; end
     1: rst<=1;
     2: rst<=0;
     4: compare<=1;
     3: begin $fdisplay(out,"end %0d clocks %0d samples %h %h peak %0d bad %0d",n,samples,h,hs,peak,bad); $fclose(out); $finish; end
    endcase
    pc<=pc+1; hold<=stim[pc+1][31:16];
   end
  end
  if(compare) begin
   n<=n+1;
   h<=h*64'd6364136223846793005+{38'd0,snd,dout,irq_n,sample};
   if(^{snd,dout,irq_n,sample}===1'bx) bad<=1;
   sample_q<=sample;
   if(snd>peak) peak<=snd; else if(-snd>peak) peak<=-snd;
   if(sample && !sample_q) begin samples<=samples+1; hs<=hs*64'd6364136223846793005+{48'd0,snd}; end
   if(n%16384==16383) $fdisplay(out,"%0d %h %h",n,h,hs);
  end
 end
endmodule
