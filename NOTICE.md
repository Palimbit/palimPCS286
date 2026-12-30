# Notices

Copyright (c) 2026 rtzor (Palimbit). GPL-3.0-or-later; the text is in
[COPYING](COPYING). Each file states its license.

Olivetti, Sound Blaster, AdLib and the other names belong to their owners. This
project is not affiliated with or endorsed by any of them.

## Work by other authors

- **JTOPL** (YM3812 FM sound), by Jose Tejada Gomez (Jotego), from
  <https://github.com/jotego/jtopl> at commit
  `7ac0c819ad274e208206f2acccbbde80aa06ed1a`. GPL-3.0-or-later; its LICENSE and
  README are in `modules/jtopl`. Modified on 22 December 2026 to use less
  logic: the parameter `COMPACT`, off by default. The unmodified copy of each
  changed file is in `modules/jtopl/upstream`, and
  `config/jtopl-dependency.json` has the hashes.
- **Sounds of the 3.5-inch floppy drive**, by Andrés del Campo,
  [RetroDriveSounds](https://github.com/andresdelcampo/RetroDriveSounds),
  recording of an Alps DF354H148F.
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes: one head
  step and the spindle noise cropped, filtered, resampled and reduced to a few
  bits for each sample.
- **Sound of the hard disk**, by Marco Bortolin,
  [IBMulator](https://github.com/barotto/IBMulator), `drive_seek.wav`.
  GPL-3.0-or-later. Changes: filtered, resampled, trimmed and reduced to a few
  bits for each sample.

- **MiSTer framework**, by Alexey Melnikov (Sorgelig) and others, from
  <https://github.com/MiSTer-devel/Template_MiSTer> at commit
  `5dda37366d02b04b8448da7b322235c1831af811`. Each file states its license.
  Two files are modified: `f2sdram_safe_terminator.sv`, by bellwood420, and
  `sys_top.sdc`; the copies are in `rtl/patched/Template_MiSTer`.

`docs/patched-sources.md` lists every modified file of the MiSTer build.

The recordings are in the `palimDriveSound` component. The notices of each
component are in its own repository.

## Not included

No BIOS, sound card program, DOS, driver, manufacturer document or disk with
contents is in this repository or in its bitstreams.
