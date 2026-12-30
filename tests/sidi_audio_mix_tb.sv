// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// pcs286_sidi_audio_mix: with steady inputs the pin carries, in any 65536
// clocks, as many ones as the level the sums give: the card's FM plus its
// voice, times 2 to the power S0, S1 or S2, held within 16 bits, plus the speaker's
// 1/8, 3/16 or 1/4 and 1/4, 1/2 or all of the disc, held again, over a middle of 32768. Corners
// and random values, the three gains.
`timescale 1ns/1ps
module sidi_audio_mix_tb #(parameter integer S0=0,S1=1,S2=2);
 reg clk=0;always #5 clk=~clk;
 reg [1:0] gain=0;reg signed [15:0] fm=0,voice=0,cd=0;reg speaker=0;reg signed [10:0] drives=0;wire audio;
 pcs286_sidi_audio_mix #(.SHIFT0(S0),.SHIFT1(S1),.SHIFT2(S2)) dut(.clk(clk),.gain(gain),.fm(fm),.voice(voice),.cd(cd),.speaker(speaker),.drives(drives),.audio(audio));
 integer ones,i,k,want,t,points=0,held=0,seed=1;
 integer said=0,voiced=0,disc=0,low=0,noise=0;
 task point(input [1:0] g,input integer value,input s);begin
  gain=g;fm=value[15:0];voice=said[15:0];speaker=s;cd=disc[15:0];drives=noise[10:0];ones=0;
  for(i=0;i<65536;i=i+1)begin @(negedge clk);ones=ones+audio;end
  t=(value+said)*(1<<(g==2?S2:g==1?S1:S0));if(t>32767)begin t=32767;held=held+1;if(said)voiced=voiced+1;end if(t<-32768)begin t=-32768;held=held+1;if(said)voiced=voiced+1;end
  if(s)t=t+(g==2?16384:g==1?12288:8192);
  t=t+(disc>>>(g==2?0:g==1?1:2))+32*noise;
  if(t>32767)begin t=32767;held=held+1;end if(t<-32768)begin t=-32768;low=low+1;end
  want=t+32768;
  if(ones!==want)begin $display("FAIL gain %0d card %0d voice %0d speaker %0d: %0d ones, %0d wanted",g,value,said,s,ones,want);$fatal(1);end
  points=points+1;
 end endtask
 integer corner[0:12];
 initial begin
  if(!$value$plusargs("seed=%d",seed))seed=1;
  corner[0]=0;corner[1]=1;corner[2]=-1;corner[3]=32767;corner[4]=-32768;corner[5]=16383;corner[6]=16384;corner[7]=-16384;corner[8]=-16385;
  corner[9]=8191;corner[10]=8192;corner[11]=-8193;corner[12]=24576;
  for(k=0;k<13;k=k+1)begin point(0,corner[k],0);point(0,corner[k],1);point(1,corner[k],0);point(1,corner[k],1);point(2,corner[k],0);point(2,corner[k],1);end
  for(k=0;k<60;k=k+1)point($urandom(seed)%3,$signed($urandom(seed))>>>(16+$urandom(seed)%4),$urandom(seed)%2);
  // The voice: alone at every gain, with the card, against the card, at both ends.
  for(k=0;k<13;k=k+1)begin said=corner[k];point(k%3,0,0);point((k+1)%3,0,1);point(0,corner[12-k],0);point(1,corner[(k+5)%13],k%2);end
  said=32767;point(0,32767,1);point(2,1,0);said=-32768;point(0,-32768,0);point(1,-20000,1);point(0,32767,0);
  for(k=0;k<60;k=k+1)begin said=$signed($urandom(seed))>>>(16+$urandom(seed)%3);point($urandom(seed)%3,$signed($urandom(seed))>>>(16+$urandom(seed)%4),$urandom(seed)%2);end
  said=0;
  if(voiced<8)begin $display("FAIL only %0d held voice sums",voiced);$fatal(1);end
  for(k=0;k<13;k=k+1)begin disc=corner[k];said=0;point(k%3,0,0);point((k+1)%3,0,1);point((k+2)%3,corner[12-k],k%2);end
  disc=-32768;point(2,-32768,0);point(1,-32768,1);disc=32767;point(2,32767,1);
  for(k=0;k<60;k=k+1)begin disc=$signed($urandom(seed))>>>(16+$urandom(seed)%3);said=$signed($urandom(seed))>>>(16+$urandom(seed)%3);point($urandom(seed)%3,$signed($urandom(seed))>>>(16+$urandom(seed)%4),$urandom(seed)%2);end
  disc=0;said=0;
  if(low<3)begin $display("FAIL only %0d low disc sums",low);$fatal(1);end
  // The drives, whatever the gain.
  for(k=0;k<40;k=k+1)begin noise=k==0?1023:k==1?-1024:$signed($urandom(seed))>>>21;disc=k%3==0?$signed($urandom(seed))>>>16:0;point(k%3,k%4==0?20000:0,k%2);end
  noise=1023;disc=32767;point(2,32767,1);noise=-1024;disc=-32768;point(2,-32768,0);noise=0;disc=0;
  // No sound: the middle at every gain, so a change of gain moves nothing.
  point(0,0,0);point(1,0,0);point(2,0,0);
  if(held<20)begin $display("FAIL only %0d held sums",held);$fatal(1);end
  $display("PASS SiDi audio mix: %0d points, %0d held sums",points,held);$finish;
 end
endmodule
