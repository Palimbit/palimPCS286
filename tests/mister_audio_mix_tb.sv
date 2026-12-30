// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// pcs286_mister_audio_mix against the sums written out, at corners and random
// values, and that its output only moves with take.
`timescale 1ns/1ps
module mister_audio_mix_tb;
 reg clk=0;always #5 clk=~clk;reg [2:0] pace=0;always @(posedge clk)pace<=pace+1'b1;wire take=pace==0;
 reg [1:0] gain=0;reg signed [15:0] fm=0,voice=0,cd=0,click=0;reg signed [10:0] drives=0;wire signed [15:0] audio;
 pcs286_mister_audio_mix dut(.clk(clk),.take(take),.gain(gain),.fm(fm),.voice(voice),.cd(cd),.click(click),.drives(drives),.audio(audio));
 reg signed [15:0] last=0;reg take_q=0;integer moved=0,high=0,low=0,card=0,k,t,c,seed=1;
 always @(posedge clk)begin take_q<=take;last<=audio;if(audio!==last&&!take_q)moved<=moved+1;end
 function signed [15:0] any(input integer n);case(n%7)0:any=16'sh7fff;1:any=16'sh8000;2:any=0;3:any=16'sd1000;default:any=$urandom(seed);endcase endfunction
 initial begin
  repeat(20)@(negedge clk);
  for(k=0;k<4000;k=k+1)begin
   gain=k%3;fm=any(k/3);voice=any($urandom(seed));cd=any($urandom(seed)>>1);click=$signed(any($urandom(seed)>>2))>>>1;drives=$urandom(seed);
   if(k%2)begin fm=fm>>>5;voice=voice>>>5;end if(k%5==0)drives=0;
   repeat(17)@(negedge clk);
   c=(fm+voice)*(gain==2?16:gain==1?8:2);if(c>32767)begin c=32767;card=card+1;end if(c<-32768)begin c=-32768;card=card+1;end
   t=c+(gain==2?click:gain==1?click-(click>>>2):click>>>1)+32*drives+(cd>>>(gain==2?0:gain==1?1:2));
   if(t>32767)begin t=32767;high=high+1;end if(t<-32768)begin t=-32768;low=low+1;end
   if(audio!==t[15:0])$fatal(1,"gain %0d fm %0d voice %0d cd %0d click %0d drives %0d: %0d, %0d wanted",gain,fm,voice,cd,click,drives,audio,t);
  end
  if(moved!=0||high<50||low<50||card<50)$fatal(1,"moved %0d high %0d low %0d card %0d",moved,high,low,card);
  $display("PASS MiSTer audio mix: 4000 points, %0d held",high+low+card);$finish;
 end
endmodule
