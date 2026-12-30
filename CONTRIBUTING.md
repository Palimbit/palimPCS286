# Contributing

This repository receives the versions that are released. Development happens in a
private repository, so a change accepted here goes there first.

- The project's own files are GPL-3.0-or-later, copyright rtzor (Palimbit). The
  files in `modules/` and the ones that `docs/patched-sources.md` lists as modified
  are by other authors: keep their headers and credits.
- The components in `vendor/` are compiled unchanged, except for the files in
  `docs/patched-sources.md`. A change to a component goes to its own repository.
- Do not add a BIOS, the program of the sound card, DOS, drivers or disks with
  files on them. Each user supplies those.
- Do not use any other 80286 core, or anything derived from one, as a source or a
  reference.
- Say how you checked a change: in simulation, with a fit and its timing, or on a
  real board. One does not stand for another.
