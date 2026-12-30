# SiDi: the sounds of the drives

With `DRIVE_SOUND=1` (and `SOUND_BLASTER=1`) the audio pins also carry the
motor and the head steps of drive A and the seeks of the fixed disk:
`palim_drive_sound_compact` of palimDriveSound, its 3.5-inch set, in one memory
block. `Audio > Drive sound` is its volume; `Volume` does not change it.

- Motor: bits 4 and 2 of the digital output register (3F2h).
- Step: the program of `pcs286_slow_devices` writes 11Ah for each step pulse,
  also those of a RECALIBRATE with the head already at track 0.
- Seek of the fixed disk: a sector outside the 64 of the one before it. The
  controller does not know the arm, so a file in sequence also sounds every 64
  sectors.

They are an effect: recordings of other drives (see NOTICE of palimDriveSound
for authors and licences), not measured on a PCS 286. Nothing goes back to the
controllers.
