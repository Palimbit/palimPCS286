// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// PC speaker output of a build without the sound card (pcs286_options.vh).
// It is the speaker part of the card's host path, unchanged: the same
// two-stage synchronizer into the service clock (pcs286_mister_audio.sv) and
// the same speaker filter and volume (pcs86_audio_mix, as sb_mister_pcs86
// uses it). With the card silent, the card path outputs exactly these samples.
// The speaker is mono: left and right carry the same sample.
module pcs286_mister_speaker(
 input wire service_clk,machine_reset_n,pc_speaker,
 input wire [1:0] speaker_volume,
 output wire signed [15:0] audio_left,audio_right
);
 (* ASYNC_REG="TRUE",altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
 reg [1:0] speaker_sync=0;
 always @(posedge service_clk)
  if(!machine_reset_n)speaker_sync<=0;else speaker_sync<={speaker_sync[0],pc_speaker};
 wire signed [15:0] pcm;
 pcs86_audio_mix filter(.clk(service_clk),.reset_n(machine_reset_n),.speaker_bit(speaker_sync[1]),
  .speaker_volume(speaker_volume),.adlib_pcm(16'sd0),.pcm(pcm));
 assign audio_left=pcm;assign audio_right=pcm;
endmodule
