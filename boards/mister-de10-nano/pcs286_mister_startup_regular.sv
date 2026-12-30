// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
module pcs286_mister_startup_regular (
    input wire reset_n,clock_25,
    input wire clk,
    input wire bios_ready, bios_downloading, bios_failed, machine_failed,
    input wire native_ready, native_hs, native_vs, native_de, native_ce,
    input wire [15:0] native_rgb,
    output wire hs, vs, de, ce, native_selected, frame_valid,
    output wire [15:0] rgb
);
    // 720x400 within the 900x449 raster used by the PCS86 on this board.
    // Keep it running independently of guest reset and ROM/SDRAM state.
    reg [9:0] x = 0;
    reg [9:0] y = 0;
    reg native_hs_q = 0, native_vs_q = 0;
    reg frame_started = 0, active_seen = 0, line_seen = 0, show_native = 0;
    reg [2:0] missed_frames = 0;
    reg native_qualified = 0;
    wire [9:0] last_x=clock_25?799:899;
    wire [9:0] last_y=clock_25?524:448;
    wire standby_frame_end = x == last_x && y == last_y;
    wire native_frame_end = native_vs && !native_vs_q;
    wire native_frame_valid = native_frame_end && frame_started && active_seen && line_seen;
    wire startup_de = x < (clock_25?640:720) && y < (clock_25?480:400);
    wire startup_hs = clock_25?!(x>=656&&x<752):!(x>=738&&x<846);
    wire startup_vs = clock_25?(y>=490&&y<492):(y>=412&&y<414);
    wire standby_idle = !startup_de && startup_hs && !startup_vs;
    wire native_idle = !native_de && native_hs && !native_vs;
    wire native_lost = !native_ready || !native_qualified || missed_frames >= 4;
    assign native_selected = show_native;
    assign frame_valid = native_ready && native_frame_valid;
    always @(posedge clk or negedge reset_n) begin
        if(!reset_n)begin
            x<=0;y<=0;native_hs_q<=0;native_vs_q<=0;frame_started<=0;
            active_seen<=0;line_seen<=0;show_native<=0;missed_frames<=0;native_qualified<=0;
        end else begin
        if (x == last_x) begin
            x <= 0;
            y <= y == last_y ? 10'd0 : y + 1'b1;
        end else begin
            x <= x + 1'b1;
        end

        native_hs_q <= native_hs;
        native_vs_q <= native_vs;
        if (!native_ready) begin
            frame_started <= 0;
            active_seen <= 0;
            line_seen <= 0;
            native_qualified <= 0;
        end else begin
            if (native_frame_end) begin
                frame_started <= 1;
                active_seen <= 0;
                line_seen <= 0;
            end else begin
                if (native_de && native_ce) active_seen <= 1;
                if (native_hs_q && !native_hs) line_seen <= 1;
            end

            if (native_frame_valid) native_qualified <= 1;
            else if (missed_frames >= 4) native_qualified <= 0;
        end

        if (native_ready && native_frame_valid) missed_frames <= 0;
        else if (standby_frame_end && missed_frames < 5) missed_frames <= missed_frames + 1'b1;

        // Move only in common blanking, after both sync pulses. If a source
        // actually stops with a pulse held, recover at the next standby blank.
        if (show_native) begin
            if (native_lost && standby_idle && (native_idle || missed_frames == 5))
                show_native <= 0;
        end else if (native_ready && native_qualified && missed_frames < 4 && standby_idle && native_idle) begin
            show_native <= 1;
        end
        end
    end

    // Keep the fallback raster and F12 available when guest video is blank.
    wire [15:0] startup_rgb = bios_failed ? 16'hb818 : machine_failed ? 16'hb000 :
                              bios_ready ? 16'h0000 : bios_downloading ? 16'h04b0 : 16'h0010;
    assign hs = show_native ? native_hs : startup_hs;
    assign vs = show_native ? native_vs : startup_vs;
    assign de = show_native ? native_de : startup_de;
    assign ce = show_native ? native_ce : 1'b1;
    assign rgb = show_native ? native_rgb : startup_de ? startup_rgb : 16'b0;
endmodule
