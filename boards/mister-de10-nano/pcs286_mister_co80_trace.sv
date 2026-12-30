// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// Passive VIDEO-domain observer and a dedicated MiSTer image slot.
module pcs286_mister_co80_trace #(
    parameter integer POST_CYCLES = 404100,
    parameter integer BLANK_CYCLES = 1616400,
    parameter integer IO_TIMEOUT = 28125000,
    parameter integer CLOCK_PROBE = 0
) (
    input wire clk, arm, export_capture,
    input wire native_selected, frame_valid, native_hs, native_vs, native_de, native_ce,
    input wire [319:0] video_state,
    input wire [31:0] refresh_count, signals, dram_sample, last_video_address, last_cpu_address,
    input wire [95:0] fault_info,
    input wire video_request, video_response, memory_request, memory_response,
    input wire port_reset_n, port_accept, port_write, port_reply, port_error,
    input wire [15:0] port_address,
    input wire [7:0] port_wdata, port_rdata,
    input wire mounted, readonly, bus_idle,
    input wire [63:0] image_size,
    input wire ack, buffer_write,
    input wire [13:0] buffer_address,
    input wire [7:0] buffer_in,
    output wire read_sector, write_sector,
    output reg [7:0] buffer_out = 0
);
    // The file keeps this marker after export, so it can be mounted again.
    localparam [63:0] MAGIC = 64'h3143525430384f43; // CO80TRC1, little endian
    localparam [2:0] IDLE=0, READ_REQUEST=1, READ_DATA=2, WRITE_REQUEST=3, WRITE_DATA=4;
    reg [2:0] io_state = IDLE;
    reg header_needed = 0, verified = 0, header_bad = 0, export_pending = 0;
    reg [7:0] header_seen = 0;
    reg [31:0] io_timer = 0;
    reg arm_q = 0, export_q = 0;
    reg manual_capture=0, export_machine_failed=0, export_service_fault=0;
    reg [95:0] exported_fault=0;
    reg armed = 0, saw_native = 0, saw_mode = 0, triggered = 0, frozen = 0;
    reg was_native = 0, was_divided = 0, hs_q = 0, vs_q = 0;
    reg [31:0] tick = 0, post_remaining = 0, capture_number = 0;
    localparam integer BLANK_WIDTH = $clog2(BLANK_CYCLES + 1);
    reg [BLANK_WIDTH-1:0] blank_count = 0;
    reg [31:0] video_requests = 0, video_responses = 0, memory_requests = 0, memory_responses = 0;
    reg [31:0] hs_edges = 0, vs_edges = 0, active_pixels = 0, pixel_enables = 0;
    reg [959:0] before_frame = 0, mode_edge = 0, orange_edge = 0, after_frame = 0;
    localparam [1:0] NO_PORT=0, STATUS_PORT=1, SEQ01_PORT=2;
    reg [1:0] pending_port=NO_PORT;
    reg [2:0] seq_index=0;
    reg [7:0] seq_pending=0, last_status=0, last_seq01=0;
    reg status_error=0, seq01_error=0, retrace_q=0;
    reg [31:0] status_reads=0, status_replies=0, status_high=0, retrace_rises=0, screen_enables=0;
    // Video probe: scan_config in bits 79-0, the divided dot clock in bit 80
    // and the vertical sync, active high, in bit 81.
    wire retrace=video_state[81];
    wire [31:0] port_detail={7'b0,seq_index,seq01_error,status_error,retrace,port_reset_n,
        pending_port,last_seq01,last_status};
    wire [191:0] io_sample={port_detail,screen_enables,retrace_rises,status_high,status_replies,status_reads};
    wire divided = video_state[80]; // SEQ01[3]
    wire lost_picture = was_native && !native_selected;
    wire picture_enabled = !video_state[69]; // SEQ01[5], screen off
    wire blanked = native_selected && !picture_enabled;
    wire busy = io_state != IDLE;
    wire [959:0] sample = {io_sample,last_cpu_address,last_video_address,dram_sample,signals,
        pixel_enables,active_pixels,vs_edges,hs_edges,memory_responses,memory_requests,
        video_responses,video_requests,refresh_count,video_state,tick};
    // Bit 3 declares the port observations in the former padding. The
    // destination signature is shared with the previous recorder.
    wire [31:0] capture_flags = {23'b0,(CLOCK_PROBE!=0),export_service_fault,export_machine_failed,manual_capture,
        1'b1,1'b1,saw_mode,saw_native,frozen};
    wire [255:0] header = {exported_fault,32'd404100,capture_flags,capture_number,MAGIC};
    wire [4095:0] packet = {after_frame[959:768],orange_edge[959:768],mode_edge[959:768],before_frame[959:768],
        after_frame[767:0],orange_edge[767:0],mode_edge[767:0],before_frame[767:0],header};
    assign read_sector = io_state == READ_REQUEST && !mounted;
    assign write_sector = io_state == WRITE_REQUEST && !mounted;

    always @(posedge clk) begin
        // Match the existing HPS image worker's registered byte output.
        buffer_out <= buffer_address < 512 ? packet[buffer_address[8:0]*8 +: 8] : 8'b0;
        arm_q <= arm;
        export_q <= export_capture;
        was_native <= native_selected;
        was_divided <= divided;
        hs_q <= native_hs;
        vs_q <= native_vs;
        tick <= tick + 1'b1;
        if (video_request) video_requests <= video_requests + 1'b1;
        if (video_response) video_responses <= video_responses + 1'b1;
        if (memory_request) memory_requests <= memory_requests + 1'b1;
        if (memory_response) memory_responses <= memory_responses + 1'b1;
        if (hs_q != native_hs) hs_edges <= hs_edges + 1'b1;
        if (vs_q != native_vs) vs_edges <= vs_edges + 1'b1;
        if (native_ce) pixel_enables <= pixel_enables + 1'b1;
        if (native_ce && native_de && picture_enabled) active_pixels <= active_pixels + 1'b1;
        retrace_q <= retrace;
        if (port_reset_n && retrace && !retrace_q) retrace_rises <= retrace_rises + 1'b1;
        // Observe the VIDEO end of the acknowledged guest bridge. Counters
        // stay monotonic across guest resets, but a cancelled reply is dropped.
        if (!port_reset_n) begin
            pending_port <= NO_PORT;
            seq_index <= 0;
        end else begin
            if (port_reply) begin
                pending_port <= NO_PORT;
                if (pending_port == STATUS_PORT) begin
                    last_status <= port_rdata;
                    status_error <= port_error;
                    if (!port_error) begin
                        status_replies <= status_replies + 1'b1;
                        if (port_rdata[3]) status_high <= status_high + 1'b1;
                    end
                end
                if (pending_port == SEQ01_PORT) begin
                    last_seq01 <= seq_pending;
                    seq01_error <= port_error;
                    if (!port_error && !seq_pending[5]) screen_enables <= screen_enables + 1'b1;
                end
            end
            if (port_accept) begin
                if (!port_write && port_address == 16'h03da) begin
                    pending_port <= STATUS_PORT;
                    status_reads <= status_reads + 1'b1;
                end
                if (port_write && port_address == 16'h03c4) seq_index <= port_wdata[2:0];
                if (port_write && port_address == 16'h03c5 && seq_index == 1) begin
                    pending_port <= SEQ01_PORT;
                    seq_pending <= port_wdata;
                end
            end
        end

        if (arm && !arm_q && !busy) begin
            armed <= 1;
            saw_native <= native_selected;
            saw_mode <= 0;
            triggered <= 0;
            frozen <= 0;
            manual_capture <= 0;
            blank_count <= 0;
            before_frame <= sample;
            mode_edge <= 0;
            orange_edge <= 0;
            after_frame <= 0;
        end else if (armed && !triggered) begin
            if (native_selected) saw_native <= 1;
            if (frame_valid && native_selected && picture_enabled && !saw_mode) before_frame <= sample;
            if (saw_native && !saw_mode && was_divided != divided) begin
                mode_edge <= sample;
                saw_mode <= 1;
            end
            if (!blanked) blank_count <= 0;
            else if (blank_count < BLANK_WIDTH'(BLANK_CYCLES)) blank_count <= blank_count + 1'b1;
            if ((saw_native && lost_picture) || (blanked && blank_count == BLANK_WIDTH'(BLANK_CYCLES-1))) begin
                orange_edge <= sample;
                post_remaining <= POST_CYCLES;
                triggered <= 1;
            end
        end else if (armed && triggered) begin
            if (post_remaining == 1) begin
                after_frame <= sample;
                armed <= 0;
                frozen <= 1;
                capture_number <= capture_number + 1'b1;
            end else post_remaining <= post_remaining - 1'b1;
        end

        // Allow a current snapshot even if native video was already lost.
        if(export_capture&&!export_q&&verified&&!frozen&&!busy)begin
            before_frame<=sample;mode_edge<=0;orange_edge<=sample;after_frame<=0;
            saw_mode<=0;saw_native<=native_selected;manual_capture<=1;
            armed<=1;triggered<=1;post_remaining<=POST_CYCLES;export_pending<=1;
        end
        if (busy) io_timer <= io_timer + 1'b1;
        else io_timer <= 0;
        if (export_capture && !export_q && verified && frozen) export_pending <= 1;
        if (arm && !arm_q && !busy) export_pending <= 0;
        if (buffer_write && ack && (io_state == READ_REQUEST || io_state == READ_DATA)
                && buffer_address < 8) begin
            header_seen[buffer_address[2:0]] <= 1;
            if (buffer_in != MAGIC[buffer_address[2:0]*8 +: 8]) header_bad <= 1;
        end
        if (mounted) begin
            header_needed <= !readonly && image_size == 512;
            verified <= 0;
            export_pending <= 0;
            io_state <= IDLE;
        end else if (busy && io_timer == IO_TIMEOUT-1) begin
            verified <= 0;
            export_pending <= 0;
            io_state <= IDLE;
        end else case (io_state)
            IDLE: if (bus_idle && !ack) begin
                if (header_needed) begin
                    header_needed <= 0;
                    header_seen <= 0;
                    header_bad <= 0;
                    io_state <= READ_REQUEST;
                end else if (verified && frozen && export_pending && !(arm && !arm_q)) begin
                    export_pending <= 0;
                    exported_fault <= fault_info;
                    export_machine_failed <= signals[21]||signals[23];
                    export_service_fault <= signals[23];
                    io_state <= WRITE_REQUEST;
                end
            end
            READ_REQUEST: if (ack) io_state <= READ_DATA;
            READ_DATA: if (!ack) begin
                verified <= (&header_seen) && !header_bad;
                io_state <= IDLE;
            end
            WRITE_REQUEST: if (ack) io_state <= WRITE_DATA;
            WRITE_DATA: if (!ack) io_state <= IDLE;
            default: io_state <= IDLE;
        endcase
    end
endmodule
