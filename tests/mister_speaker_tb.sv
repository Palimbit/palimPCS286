// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// PC speaker output of the MiSTer build without the sound card
// (pcs286_mister_speaker). The PIT/port 61h speaker bit comes from the CPU
// clock; the output is compared, every service clock, with a behavioural
// model of the speaker filter written here from its description in
// pcs86_audio_mix.sv (300-cycle windows, 32 PCM units per high cycle, DC
// removal with 1/1024 steps rounded away from zero, volume as a right shift,
// 3 = mute), behind a two-stage synchronizer. Functional simulation only.
`timescale 1ns/1ps
module mister_speaker_tb;
 reg cpu_clk=0,service_clk=0;
 always #10.416667 cpu_clk=~cpu_clk;     // 48 MHz CPU clock
 always #17.777778 service_clk=~service_clk; // 28.125 MHz service clock
 reg machine_reset_n=0,pc_speaker=0;reg [1:0] volume=0;
 wire signed [15:0] left,right;
 pcs286_mister_speaker dut(.service_clk(service_clk),.machine_reset_n(machine_reset_n),.pc_speaker(pc_speaker),
  .speaker_volume(volume),.audio_left(left),.audio_right(right));
 // Speaker bit in the CPU domain: a square wave of tone_half CPU clocks per
 // half period, or a constant level.
 integer tone_half=0,tone_count=0;reg constant_level=0;
 always @(posedge cpu_clk)begin
  if(tone_half==0)pc_speaker<=constant_level;
  else if(tone_count>=tone_half-1)begin tone_count<=0;pc_speaker<=!pc_speaker;end
  else tone_count<=tone_count+1;
 end
 // Model.
 reg [1:0] model_sync=0;integer cycle=0,highs=0;longint dc=0,target,err,step;
 longint sample=0;
 function automatic longint out_of(input longint s,input [1:0] v);
  return v==3 ? 0 : (s>>>v);
 endfunction
 integer mismatches=0,nonzero=0,checked=0;integer max_seen=0,min_seen=0;
 always @(posedge service_clk)begin
  if(machine_reset_n)begin
   checked<=checked+1;
   if(left!==16'(out_of(sample,volume)))begin
    mismatches<=mismatches+1;
    if(mismatches<5)$display("MISMATCH t=%0t left=%0d model=%0d",$time,left,out_of(sample,volume));
   end
   if(left!=0)nonzero<=nonzero+1;
   if(left>max_seen)max_seen<=left;if(left<min_seen)min_seen<=left;
  end else if(left!==0||right!==0)begin
   $display("FATAL: output %0d/%0d during machine reset",left,right);$fatal(1,"reset");
  end
  if(left!==right)begin $display("FATAL: left %0d right %0d",left,right);$fatal(1,"mono");end
  if(!machine_reset_n)begin model_sync<=0;cycle<=0;highs<=0;dc<=0;sample<=0;end
  else begin
   model_sync<={model_sync[0],pc_speaker};
   if(cycle==299)begin
    target=longint'(highs+model_sync[1])*(longint'(1)<<21);
    err=target-dc;
    step=err>=0 ? (err+1023)/1024 : -(((-err)+1023)/1024);
    dc<=dc+step;sample<=err>>>16;cycle<=0;highs<=0;
   end else begin cycle<=cycle+1;highs<=highs+model_sync[1];end
  end
 end
 task wait_service(input integer n);repeat(n)@(posedge service_clk);endtask
 // Counters are cleared between clock edges, away from their updates.
 task clear_stats;begin @(negedge service_clk);nonzero=0;max_seen=0;min_seen=0;end endtask
 task expect_clean(input string what);
  if(mismatches!=0)begin $display("FATAL: %0d model mismatches (%s)",mismatches,what);$fatal(1,"model");end
 endtask
 integer full_max,full_min;
 initial begin
  // Reset with the speaker running: the output stays silent.
  tone_half=24000;wait_service(4000);
  // Full volume, ~1 kHz tone (24000 CPU clocks per half period); peaks are
  // taken after five time constants of the DC removal.
  machine_reset_n=1;wait_service(1500000);clear_stats;wait_service(200000);expect_clean("full volume");
  if(nonzero<100000||max_seen<4000||min_seen>-4000)begin
   $display("FATAL: tone did not reach the output: nonzero=%0d max=%0d min=%0d",nonzero,max_seen,min_seen);$fatal(1,"tone");end
  full_max=max_seen;full_min=min_seen;
  $display("tone full volume: %0d nonzero samples, peak %0d/%0d",nonzero,full_max,full_min);
  // 50% and 25%: the model checks every sample; the peaks follow the shift.
  volume=1;clear_stats;wait_service(200000);expect_clean("50%");
  if(max_seen>full_max/2+300||max_seen<full_max/2-300||min_seen<full_min/2-300||min_seen>full_min/2+300)begin
   $display("FATAL: 50%% volume peaks %0d/%0d",max_seen,min_seen);$fatal(1,"volume1");end
  $display("tone 50%%: peak %0d/%0d",max_seen,min_seen);
  volume=2;clear_stats;wait_service(200000);expect_clean("25%");
  if(max_seen>full_max/4+150||max_seen<full_max/4-150||min_seen<full_min/4-150||min_seen>full_min/4+150)begin
   $display("FATAL: 25%% volume peaks %0d/%0d",max_seen,min_seen);$fatal(1,"volume2");end
  $display("tone 25%%: peak %0d/%0d",max_seen,min_seen);
  volume=3;clear_stats;wait_service(200000);expect_clean("mute");
  if(nonzero!=0)begin $display("FATAL: mute let %0d samples through",nonzero);$fatal(1,"mute");end
  // Restart (machine reset) clears the filter; then a constant level is DC
  // and the output settles back to exactly zero.
  volume=0;machine_reset_n=0;wait_service(100);machine_reset_n=1;
  tone_half=0;constant_level=1;wait_service(4500000);expect_clean("constant level");
  clear_stats;wait_service(30000);
  if(nonzero!=0||left!=0)begin $display("FATAL: constant speaker level not removed: %0d nonzero, now %0d",nonzero,left);$fatal(1,"dc");end
  $display("PASS MISTER SPEAKER: no card; %0d samples equal to the model; tone peak %0d/%0d at 100%%, shifted at 50%%/25%%, silent when muted and in reset, mono, DC removed",
   checked,full_max,full_min);
  $finish;
 end
endmodule
