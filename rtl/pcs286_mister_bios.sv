// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Accept the MiSTer index-zero boot ROM, with byte addresses from hps_io: the
// 131,072 bytes of the BIOS, or 135,168 with the 4,096 bytes of the sound
// card's DSP program after them. Any other length is refused.
module pcs286_mister_bios (
    input  wire        clk,
    input  wire        ioctl_download,
    input  wire        ioctl_wr,
    input  wire [15:0] ioctl_index,
    input  wire [26:0] ioctl_addr,
    input  wire [7:0]  ioctl_dout,
    output wire        ready,
    output reg         failed = 0,
    output wire        bios_write,
    output wire [15:0] bios_word,
    output wire [15:0] bios_data,
    // The DSP program, a byte at a time. program_valid: the accepted file has one.
    output wire        program_write,
    output wire [11:0] program_address,
    output wire [7:0]  program_data,
    output wire        program_valid
);
    localparam [17:0] ROM_BYTES = 18'd131072;
    localparam [17:0] FULL_BYTES = 18'd135168;
    wire downloading = ioctl_download && ioctl_index == 0;
    reg active = 0;
    reg valid_image = 0;
    reg with_program = 0;
    reg invalid_transfer = 0;
    reg [17:0] received = 0;
    reg [7:0] low_byte = 0;
    wire expected_byte = received < FULL_BYTES && ioctl_addr == {9'b0, received};

    assign ready = valid_image && !downloading;
    assign bios_write = downloading && active && ioctl_wr && expected_byte &&
                       !invalid_transfer && !received[17] && received[0];
    assign bios_word = received[16:1];
    assign bios_data = {ioctl_dout, low_byte};
    assign program_write = downloading && active && ioctl_wr && expected_byte &&
                           !invalid_transfer && received[17];
    assign program_address = received[11:0];
    assign program_data = ioctl_dout;
    assign program_valid = ready && with_program;
    wire complete = received == ROM_BYTES || received == FULL_BYTES;

    // This state belongs to the FPGA load, not to guest or menu reset.
    always @(posedge clk) begin
        active <= downloading;
        if (downloading && !active) begin
            valid_image <= 0;
            invalid_transfer <= ioctl_wr;
            received <= 0;
            failed <= 0;
        end else if (downloading && ioctl_wr && !invalid_transfer) begin
            if (!expected_byte) begin
                invalid_transfer <= 1;
            end else begin
                if (!received[0]) low_byte <= ioctl_dout;
                received <= received + 1'b1;
            end
        end else if (!downloading && active) begin
            valid_image <= !invalid_transfer && complete;
            with_program <= received == FULL_BYTES;
            failed <= invalid_transfer || !complete;
        end
    end
endmodule
