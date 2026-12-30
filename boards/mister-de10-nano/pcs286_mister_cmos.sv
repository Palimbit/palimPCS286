// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// P286NVR1 journal from services/demistify/cmos.c over the MiSTer sector worker.
//
// host_time_valid with host_time (pcs286_mister_host_time): while the saved
// bytes are restored, the seconds, minutes, hours, day of the week, day, month
// and year (0, 2, 4, 6 to 9) and the century (CENTURY_BYTE) are the host's
// instead of the saved ones. Only if the saved register B (0Bh) asks for BCD
// and 24 hours, which is the format of host_time; every other byte is the
// saved one. host_time_busy: host_time has to stay unchanged.
`timescale 1ns/1ps
module pcs286_mister_cmos #(
    parameter integer MOUNT_WAIT = 1 << 22,
    // 2.5 s of clk, longer than the wait of the image service.
    parameter integer READ_TIMEOUT = 120000000,
    parameter integer CENTURY_BYTE = 50
) (
    input wire clk, reset, boot_done,
    input wire host_time_valid, input wire [55:0] host_time, output wire host_time_busy,
    input wire mount_valid, mount_present, mount_writable,
    input wire [31:0] mount_epoch,
    output wire req_valid, req_write, req_slot,
    output wire [31:0] req_epoch,
    input wire req_ready,
    output wire write_valid,
    output wire [8:0] write_index,
    output wire [7:0] write_data,
    input wire write_ready, rsp_valid,
    input wire [3:0] rsp_error,
    output wire rsp_ready,
    output wire [8:0] read_addr,
    input wire [7:0] read_data,
    output wire uio_start, uio_stop, uio_valid,
    output reg [7:0] uio_rx,
    input wire [7:0] uio_tx
);
    localparam [4:0] MOUNT=0, READ_REQ=1, READ_RSP=2, READ_WAIT=3, READ_BYTE=4,
        READ_RELEASE=5, CHOOSE=6, RESTORING=7, IDLE=8, POLLED=9,
        SAVE_REQ=10, SAVE_WAIT=11, SAVE_BYTE=12, SAVE_RSP=13,
        FRAME_START=14, FRAME_WAIT=15, FRAME_BYTE=16, FRAME_END=17;
    localparam [7:0] QUERY=8'he8, SNAPSHOT=8'he9, FETCH=8'hea, RESTORE=8'heb, RESULT=8'hec;
    localparam [63:0] MAGIC = 64'h3152564e36383250; // P286NVR1, little endian
    reg [4:0] state=MOUNT, frame_next=IDLE;
    reg [7:0] command=0, frame_index=0, flags=0, result_code=0;
    reg [31:0] token=0, timer=0;
    reg mounted=0, writable=0, writing_allowed=0;
    reg [31:0] epoch=0, selected_epoch=0;
    reg slot=0, have_record=0, last_slot=0, blank_first=0;
    reg [31:0] last_generation=0, record_generation=0, stored_crc=0, crc='1;
    reg record_shape=1, all_zero=1;
    reg [1:0] bcd_24h=0;
    reg use_host_time=0;
    reg [8:0] index=0;
    wire [31:0] next_generation=last_generation+1'b1;
    wire [31:0] generation_delta=record_generation-last_generation;
    wire record_valid=record_shape && stored_crc==~crc;
    wire unchanged=!mount_valid && epoch==selected_epoch;
    wire payload_scan=state==READ_BYTE && index>=16 && index<144;
    wire payload_fetch=state==FRAME_BYTE && command==FETCH && frame_index>=5;
    wire [6:0] frame_payload_index=7'(frame_index-8'd5);
    wire [6:0] sector_payload_index=7'(index-9'd16);
    wire frame_data=state>=FRAME_START;
    wire [7:0] payload_address={slot,frame_data?frame_payload_index:sector_payload_index};
    (* ramstyle="M10K" *) reg [7:0] payload[0:255];
    reg [7:0] payload_q;
    always @(posedge clk) begin
        if (payload_scan || payload_fetch)
            payload[payload_address]<=payload_scan?read_data:uio_tx;
        payload_q<=payload[payload_address];
    end

    function automatic [31:0] update_crc(input [31:0] old_crc,input [7:0] octet);
        reg [31:0] c;
        begin
            c=old_crc^{24'b0,octet};
            for (integer i=0;i<8;i=i+1)
                c=(c>>1)^(c[0]?32'hedb88320:32'b0);
            update_crc=c;
        end
    endfunction

    task automatic start_frame(input [7:0] next_command,input [4:0] continuation);
        begin
            command<=next_command;
            frame_next<=continuation;
            frame_index<=0;
            state<=FRAME_START;
        end
    endtask

    // Register B bits 2:1: 0 = BCD, 1 = 24 hours. The clock chip's day of the
    // week goes from 1 (Sunday) to 7.
    reg [7:0] restored;
    always @* begin
        restored=payload_q;
        if (use_host_time) case (frame_payload_index)
            0: restored=host_time[7:0];
            2: restored=host_time[15:8];
            4: restored=host_time[23:16];
            6: restored=host_time[55:48]+8'd1;
            7: restored=host_time[31:24];
            8: restored=host_time[39:32];
            9: restored=host_time[47:40];
            7'(CENTURY_BYTE): restored=8'h20;
            default: ;
        endcase
    end
    assign host_time_busy=use_host_time;

    assign req_valid=(state==READ_REQ || state==SAVE_REQ) && unchanged;
    assign req_write=state==SAVE_REQ;
    assign req_slot=slot;
    assign req_epoch=selected_epoch;
    assign write_valid=state==SAVE_BYTE;
    assign write_index=index;
    assign write_data=index<8 ? 8'(MAGIC>>(8*index[2:0])) :
        index<12 ? 8'(next_generation>>(8*index[1:0])) :
        index==12 ? 8'd128 : index<16 ? 8'b0 :
        index<144 ? payload_q : index<148 ? 8'((~crc)>>(8*index[1:0])) : 8'b0;
    assign rsp_ready=state!=READ_RSP && state!=READ_WAIT && state!=READ_BYTE;
    assign read_addr=index;
    assign uio_start=state==FRAME_START;
    assign uio_stop=state==FRAME_END;
    assign uio_valid=state==FRAME_BYTE;
    always @* begin
        uio_rx=0;
        if (frame_index==0) uio_rx=command;
        else if (command!=QUERY && frame_index<=4)
            uio_rx=8'(token>>(8*2'(frame_index-1'b1)));
        else if (command==RESULT) uio_rx=result_code;
        else if (command==RESTORE) uio_rx=restored;
    end

    always @(posedge clk) begin
        if (reset) begin
            state<=MOUNT;timer<=0;mounted<=0;writable<=0;writing_allowed<=0;
            epoch<=0;selected_epoch<=0;slot<=0;have_record<=0;last_slot<=0;
            last_generation<=0;blank_first<=0;token<=0;flags<=0;index<=0;
            bcd_24h<=0;use_host_time<=0;
        end else begin
            if (mount_valid) begin
                mounted<=mount_present;writable<=mount_writable;epoch<=mount_epoch;
                writing_allowed<=0;
            end
            case (state)
                MOUNT: if (mounted && !mount_valid) begin
                    selected_epoch<=epoch;timer<=0;state<=READ_REQ;
                end else if (timer==MOUNT_WAIT-1) begin
                    result_code<=2;start_frame(RESULT,IDLE);
                end else timer<=timer+1'b1;
                READ_REQ: if (!unchanged || timer==READ_TIMEOUT-1) state<=CHOOSE;
                else if (req_ready) begin
                    index<=0;crc<='1;stored_crc<=0;record_generation<=0;
                    record_shape<=1;all_zero<=1;timer<=0;state<=READ_RSP;
                end else timer<=timer+1'b1;
                READ_RSP: if (!unchanged || timer==READ_TIMEOUT-1) state<=CHOOSE;
                else if (rsp_valid) state<=rsp_error==0?READ_WAIT:CHOOSE;
                else timer<=timer+1'b1;
                READ_WAIT: state<=READ_BYTE;
                READ_BYTE: begin
                    if (read_data!=0) all_zero<=0;
                    if (index<144) crc<=update_crc(crc,read_data);
                    if (index>=8 && index<12) record_generation[8*index[1:0]+:8]<=read_data;
                    if (index>=144 && index<148) stored_crc[8*index[1:0]+:8]<=read_data;
                    if ((index<8 && read_data!=8'(MAGIC>>(8*index[2:0]))) ||
                        (index>=12 && index<16 && read_data!=(index==12?8'd128:8'b0)) ||
                        (index==26 && read_data[7]) || ((index==28 || index==29) && read_data!=0))
                        record_shape<=0;
                    if (index==27) bcd_24h[slot]<=read_data[2:1]==2'b01;
                    if (index==511) state<=READ_RELEASE;
                    else begin index<=index+1'b1;state<=READ_WAIT;end
                end
                READ_RELEASE: begin
                    if (record_valid && unchanged &&
                        (!have_record || (generation_delta!=0 && !generation_delta[31]))) begin
                        have_record<=1;last_slot<=slot;last_generation<=record_generation;
                    end
                    if (!slot && unchanged) begin
                        blank_first<=all_zero;slot<=1;timer<=0;state<=READ_REQ;
                    end else begin
                        // A valid prior slot or an entirely blank file establishes ownership.
                        writing_allowed<=unchanged && writable &&
                            (have_record || record_valid || (blank_first && all_zero));
                        state<=CHOOSE;
                    end
                end
                CHOOSE: if (have_record && unchanged) begin
                    slot<=last_slot;timer<=0;start_frame(RESTORE,RESTORING);
                    use_host_time<=host_time_valid && bcd_24h[last_slot];
                end else begin
                    result_code<=2;timer<=0;start_frame(RESULT,IDLE);
                end
                RESTORING: begin
                use_host_time<=0;
                if (boot_done) begin timer<=0;state<=IDLE;end
                else if (timer==1023) begin
                    writing_allowed<=0;result_code<=2;start_frame(RESULT,IDLE);
                end else timer<=timer+1'b1;
                end
                IDLE: if (writing_allowed && unchanged && boot_done) begin
                    if (timer[10]) begin timer<=0;start_frame(QUERY,POLLED);end
                    else timer<=timer+1'b1;
                end
                POLLED: if (!writing_allowed || !unchanged) state<=IDLE;
                else if (flags[2]) begin
                    slot<=have_record?!last_slot:1'b0;
                    start_frame(FETCH,SAVE_REQ);
                end else if (flags[1]) start_frame(SNAPSHOT,IDLE);
                else state<=IDLE;
                SAVE_REQ: if (!unchanged) begin
                    result_code<=1;start_frame(RESULT,IDLE);
                end else if (req_ready) begin
                    index<=0;crc<='1;state<=SAVE_WAIT;
                end
                SAVE_WAIT: state<=SAVE_BYTE;
                SAVE_BYTE: if (write_ready) begin
                    if (index<144) crc<=update_crc(crc,write_data);
                    if (index==511) state<=SAVE_RSP;
                    else begin index<=index+1'b1;state<=SAVE_WAIT;end
                end
                SAVE_RSP: if (rsp_valid) begin
                    if (rsp_error==0 && unchanged) begin
                        have_record<=1;last_slot<=slot;last_generation<=next_generation;
                        result_code<=0;
                    end else begin
                        writing_allowed<=0;result_code<=1;
                    end
                    start_frame(RESULT,IDLE);
                end
                FRAME_START: state<=FRAME_WAIT;
                FRAME_WAIT: state<=FRAME_BYTE;
                FRAME_BYTE: begin
                    if (command==QUERY && frame_index==1) flags<=uio_tx;
                    if (command==QUERY && frame_index>=2)
                        token[8*2'(frame_index-8'd2)+:8]<=uio_tx;
                    if (command==SNAPSHOT || ((command==QUERY || command==RESULT) && frame_index==5) ||
                        ((command==FETCH || command==RESTORE) && frame_index==132))
                        state<=FRAME_END;
                    else begin frame_index<=frame_index+1'b1;state<=FRAME_WAIT;end
                end
                FRAME_END: state<=frame_next;
                default: state<=MOUNT;
            endcase
        end
    end
endmodule
