// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Service-clock speaker integration + DC removal and saturating mono mix.
// At28.125MHz,300-cycle windows give93.75kHz updates; this is a functional
// audio filter, not a measured model of the original speaker/amplifier.
module pcs86_audio_mix #(parameter integer WINDOW_CYCLES=300)(
 input wire clk,reset_n,speaker_bit,
 input wire [1:0] speaker_volume,
 input wire signed [15:0] adlib_pcm,
 output wire signed [15:0] pcm
);
 localparam integer CW=$clog2(WINDOW_CYCLES+1);
 reg [CW-1:0] cycle=0,high_count=0;
 reg signed [31:0] dc_q16=0;
 reg signed [15:0] speaker_sample=0;
 wire [CW:0] high_sum={1'b0,high_count}+speaker_bit;
 wire signed [31:0] high_wide=$signed({1'b0,high_sum});
 // 32 PCM units per high service-clock sample:9600 full-scale at300 cycles.
 wire signed [31:0] target_q16=high_wide <<< 21;
 wire signed [31:0] error_q16=target_q16-dc_q16;
 // Round decay away from zero so constant/DC input eventually becomes
 // exactly silent rather than retaining a negative one-LSB offset forever.
 wire signed [31:0] dc_step=error_q16>=0 ? ((error_q16+32'sd1023)>>>10) :
     -(((-error_q16)+32'sd1023)>>>10);
 always @(posedge clk)begin
  if(!reset_n)begin cycle<=0;high_count<=0;dc_q16<=0;speaker_sample<=0;end
  else if(cycle==WINDOW_CYCLES-1)begin
   cycle<=0;high_count<=0;dc_q16<=dc_q16+dc_step;
   speaker_sample<=error_q16>>>16;
  end else begin cycle<=cycle+1'b1;high_count<=high_sum;end
 end
 wire signed [15:0] speaker_pcm=speaker_volume==3?16'sd0:(speaker_sample>>>speaker_volume);
 wire signed [16:0] mixed={adlib_pcm[15],adlib_pcm}+{speaker_pcm[15],speaker_pcm};
 assign pcm=!reset_n ? 16'sd0 : (mixed>17'sd32767 ? 16'sh7fff :
     (mixed < -17'sd32768 ? 16'sh8000 : mixed[15:0]));
endmodule
