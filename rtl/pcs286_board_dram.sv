// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// DRAM fitted on the PCS286 system board: one or two banks, 16 bits wide, both
// of the same chip depth. 256K-deep chips (nine address lines: the 256K-bit
// DRAM of the GC101/GC102 data sheet, or the board's 256K x 4 parts) give a
// 512 KiB bank; 1M-deep chips (ten address lines, MA9) give a 2 MiB bank
// (data sheet p.17, p.21). A bank is a pair of parts, 16 bits wide. The
// board has a 256K-deep pair soldered on; module pairs add to it. On the real
// board the soldered pair is disabled when 1M-deep modules are fitted (owner
// observation), and one 1M-deep pair answers as bank 0: RSEL 110, which BIOS
// 1.42 keeps for it, decodes one bank. The board option chooses what is fitted:
//   0: bank 0, 256K-deep (512 KiB: the soldered memory, no modules);
//   1: banks 0 and 1, 256K-deep (1 MiB: soldered pair and one module pair);
//   2: bank 0, 1M-deep (2 MiB: one module pair);
//   3-7: banks 0 and 1, 1M-deep (4 MiB: two module pairs).
// Addresses decoded to bank 1 when it is not fitted are open bus.
// ram_mib must be stable outside reset. With RUNTIME_RAM=0, RAM_MIB is used.
module pcs286_board_dram #(
    parameter integer RAM_MIB = 1,
    parameter RUNTIME_RAM = 0
) (
    input logic [2:0] ram_mib,
    output wire bank1_fitted, // bank 0 is always fitted
    output wire chips_1m      // 1M-deep chips (both banks)
);
    wire [2:0] population = RUNTIME_RAM != 0 ? ram_mib : 3'(RAM_MIB);
    assign bank1_fitted = population != 3'd0 && population != 3'd2;
    assign chips_1m = population >= 3'd2;
    generate if (RAM_MIB != 1 && RAM_MIB != 2 && RAM_MIB != 4) begin : invalid_population
        initial $fatal(1, "PCS286 RAM_MIB must be 1, 2 or 4");
    end endgenerate
endmodule
