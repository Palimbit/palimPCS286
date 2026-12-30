// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
`timescale 1ns/1ps
// Logical 32-bit planar CPU port, BL8 video quads. One complete CPU operation
// (two physical writes, or one read burst) is indivisible relative to video.
// BASE_WORD must be eight-halfword aligned and <=FE0000h for a 256KiB window.
module pvga1a_fullrate_bridge #(parameter [23:0] BASE_WORD=0) (
    input wire clk,reset_n,initialized,output wire bridge_idle,
    input wire cpu_valid,cpu_write,input wire [15:0] cpu_addr,
    input wire [31:0] cpu_wdata,input wire [3:0] cpu_wmask,
    output wire cpu_ready,cpu_rsp_error,output reg cpu_rsp_valid=0,
    output reg [31:0] cpu_rsp_rdata=0,
    input wire video_valid,video_reserved,input wire [15:0] video_addr,
    output wire video_ready,output reg video_rsp_valid=0,
    output reg [127:0] video_rsp_rdata=0,
    output reg video_word_valid=0,output reg [1:0] video_word_index=0,
    output reg [31:0] video_word_data=0,
    output wire request,write,output wire [23:0] word_address,
    output wire [15:0] write_data,output wire [1:0] byte_mask,
    input wire ready,done,read_valid,input wire [2:0] read_index,
    input wire [15:0] read_data
);
    localparam IDLE=0,ISSUE=1,WAIT=2,ISSUE_HIGH=3,WAIT_HIGH=4;
    reg [2:0] state=IDLE;
    assign bridge_idle=state==IDLE && !cpu_rsp_valid && !video_rsp_valid && !video_word_valid;
    reg owner_cpu=0,saved_write=0;
    reg [15:0] address=0,low=0;
    reg [31:0] data=0,cpu_read=0;
    reg [3:0] mask=0;
    reg [127:0] quad=0;
    reg [1:0] video_run=0;
    wire choose_cpu=cpu_valid && !(video_valid || video_reserved);
    assign cpu_ready=reset_n && initialized && state==IDLE && ready && choose_cpu;
    assign video_ready=reset_n && initialized && state==IDLE && ready && !choose_cpu && video_addr[1:0]==0;
    assign cpu_rsp_error=1'b0;
    assign request=reset_n && initialized && ((state==IDLE && (choose_cpu || (video_valid && video_addr[1:0]==0))) || state==ISSUE_HIGH);
    assign write=state==IDLE ? choose_cpu && cpu_write : saved_write;
    wire high_word=state==ISSUE_HIGH || state==WAIT_HIGH;
    wire [15:0] selected_address=state==IDLE?(choose_cpu?cpu_addr:video_addr):address;
    wire [23:0] physical=BASE_WORD+{7'b0,selected_address,1'b0};
    assign word_address=write?(physical+{23'b0,high_word}):{physical[23:3],3'b0};
    assign write_data=state==IDLE?cpu_wdata[15:0]:high_word?data[31:16]:data[15:0];
    assign byte_mask=state==IDLE?(choose_cpu && cpu_write?~cpu_wmask[1:0]:2'b0):saved_write?~(high_word?mask[3:2]:mask[1:0]):2'b0;
    always @(posedge clk)begin
        if(!reset_n)begin
            state<=IDLE;owner_cpu<=0;saved_write<=0;video_run<=0;
            cpu_rsp_valid<=0;video_rsp_valid<=0;video_word_valid<=0;
            cpu_rsp_rdata<=0;video_rsp_rdata<=0;video_word_data<=0;video_word_index<=0;
            address<=0;data<=0;mask<=0;quad<=0;low<=0;cpu_read<=0;
        end else begin
            cpu_rsp_valid<=0;video_rsp_valid<=0;video_word_valid<=0;
            case(state)
                IDLE:if(cpu_valid && cpu_ready || video_valid && video_ready)begin
                    owner_cpu<=choose_cpu;saved_write<=choose_cpu && cpu_write;
                    address<=choose_cpu?cpu_addr:video_addr;
                    data<=cpu_wdata;mask<=cpu_wmask;state<=WAIT;
                    if(choose_cpu)video_run<=0;
                    else if(video_run<2)video_run<=video_run+1'b1;
                end
                ISSUE:if(request && ready)state<=WAIT;
                WAIT:begin
                    if(read_valid && !saved_write)begin
                        quad[read_index*16+:16]<=read_data;
                        if(!owner_cpu && read_index==7)begin video_rsp_valid<=1;video_rsp_rdata<={read_data,quad[111:0]};end
                        if(!read_index[0])low<=read_data;
                        else if(!owner_cpu)begin
                            video_word_valid<=1;video_word_index<=read_index[2:1];video_word_data<={read_data,low};
                        end
                        if(owner_cpu && read_index[2:1]==address[1:0])begin
                            if(read_index[0])cpu_read[31:16]<=read_data;
                            else cpu_read[15:0]<=read_data;
                        end
                    end
                    if(done)begin
                        if(saved_write)state<=ISSUE_HIGH;
                        else begin
                            if(owner_cpu)begin cpu_rsp_valid<=1;cpu_rsp_rdata<=cpu_read;end
                            
                            state<=IDLE;
                        end
                    end
                end
                ISSUE_HIGH:if(request && ready)state<=WAIT_HIGH;
                WAIT_HIGH:if(done)begin cpu_rsp_valid<=1;cpu_rsp_rdata<=0;state<=IDLE;end
                default:state<=IDLE;
            endcase
        end
    end
endmodule
