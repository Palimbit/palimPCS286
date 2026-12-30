# Modified and generated files of the MiSTer build

The MiSTer build compiles the components of `vendor/` and `modules/` as they
are, but for the files below. Each entry of `config/build-inputs.json` names
the file it is taken from; a modified copy also has the file it was made from
(`patched_from`) with its SHA-256.

## Files shared with the Olivetti PCS 86 core (`rtl/pcs86/`)

Thirteen files by rtzor (Palimbit), GPL-3.0-or-later, taken from the
development repository of the Olivetti PCS 86 core at commit `607221a` on
28 December 2026, when their licence headers were completed. Eight have no other
change. The five others:

| File | Change |
| --- | --- |
| `platform/mister_pcs86_rw_images.sv` | No write policy input; `img_mounted` to the worker. Module renamed `pcs286_mister_images`, separate client clock |
| `platform/mister_pcs86_rw_mounts.sv` | The write policy of the menu no longer mounts again. Module renamed `pcs286_mister_mounts`; image sizes of the PCS 286; write policy per slot |
| `platform/mister_pcs86_image_rw_worker.sv` | A request the host has not started is taken back when its image changes, with an error and without stopping the service. A request past the limit gives an error and waits for the host |
| `storage/pcs86_sector_rw_cdc3.v` | `ramstyle` M9K to M10K with `no_rw_check`; simulation-only assertions |
| `management/media_sector_rw_bridge3.v` | `ramstyle` M9K to M10K; a changed image no longer stops the service |

## Modified files of other authors (`rtl/patched/`)

Each keeps the notices and the licence of its original.

| File | Original | Change |
| --- | --- | --- |
| `Template_MiSTer/sys/f2sdram_safe_terminator.sv` | `modules/Template_MiSTer` (`5dda373`), by bellwood420 | A reset leaves no open burst on the DDR3 port, also the first one after the configuration of the FPGA |
| `Template_MiSTer/sys/sys_top.sdc` | same | The clock group of the framework PLL names the clocks of this core |

## Project files (`boards/mister-de10-nano/derived/`)

- `PCS286.qsf` comes from `Template.qsf` of the MiSTer framework. The seed of
  the fitter is in `config/build-inputs.json`.
- `video-boot.hex` is the start image of the program memory, made from the
  project's own test program. It holds no BIOS code; the BIOS is loaded when
  the core starts.
