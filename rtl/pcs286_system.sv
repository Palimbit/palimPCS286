// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). Functional PCS286 AT composition.
// Native enables supplied by board; no fixed MHz, SDRAM or pin timing claim.
`timescale 1ns/1ps
module pcs286_system #(parameter integer RUNTIME_RAM=0,BUS_EARLY_READY=0,MODE=0,VIDEO_ENABLE=0,IO_HOLES_FF=0,FDC_ENABLE=0,FDC_DRIVE_A=0,EXTERNAL_ATA_ENABLE=0,EXTERNAL_RTC_ENABLE=0,KBC_83_COMPAT=0,PIC_OPTIONAL_ICW4=0,KBC_INDEPENDENT_INPUT=0,EXTERNAL_AUDIO_ENABLE=0,KEYBOARD_REPLY_PRIORITY=0,COMPACT_CPU=0,KEYBOARD_POR_TICKS=150000,KEYBOARD_BAT_TICKS=300000,KEYBOARD_COMPACT=0,
 // PS/2 mouse on the keyboard controller's auxiliary port and IRQ12
 // (pcs286_at_devices).
 MOUSE_ENABLE=0,
 // An AdLib card in a slot: 388h and 389h go to the external I/O channel.
 EXTERNAL_ADLIB_ENABLE=0,
 // A second IDE channel in a slot: 170h-177h and 376h go to the external
 // I/O channel, 170h as words.
 EXTERNAL_CDROM_ENABLE=0,
 // HT101A functions with fewer registers (pcs286_at_devices).
 DEVICES_COMPACT=0,
 // 1 or 2: the memory path with fewer registers (pcs286_cpu_bridge COMPACT),
 // and the I/O request of the bridge is not copied (pcs286_io_word_split
 // HELD=1). 2 needs the routes of the two bytes of a word to agree as
 // tests/route_word_tb.sv checks.
 BRIDGE_COMPACT=0,
 // pcs286_cpu_bridge.
 IO_WAIT_STATES=1,
 // One microcontroller for the slow devices (pcs286_at_devices).
 SLOW_ENGINE=0,
 // drive_motor and drive_step without that microcontroller (pcs286_at_devices).
 DRIVE_EVENTS=0,
 // VL16C451 BIDEN strap (pcs286_at_devices LPT_BIDEN).
 LPT_BIDEN=0,
 // Production profile: no guest-initiated motherboard I/O returns a bus error.
 // Word accesses to byte ports are converted, the chips apply their own
 // behaviour, and any remaining refusal is dropped (read FFh when unmapped)
 // and counted in diagnostic[31:13] as {count[2:0],port[15:0]}.
 GUEST_SAFE=0,
 // Diagnostic builds only: the CPU reset recorder at 2E0h-2EFh
 // (pcs286_diag_reset). 0 in every product build.
 DIAG_RESET=0,
 // An 80287 in the coprocessor socket (pcs286_npx: 00F8h-00FFh, the busy
 // latch, IRQ13, F0h/F1h). 0: the socket is empty, as before.
 NPX_PRESENT=0)(
 output wire [127:0] diagnostic,
 output wire [127:0] cpu_stop_debug,
 output wire [319:0] cpu_debug,output wire [127:0] bus_debug,
 input wire clk,reset,cpu_ce,service_tick,pit_tick,rtc_tick,
`ifdef PCS286_CPU_CLOCK_2X
 // The processor is on cpu_clk, twice clk and in phase with it. Its enable is
 // the last cpu_clk cycle of the clk cycle of board_cpu_ce, so the rest of
 // the board sees the processor change on the same clk edges.
 input wire cpu_clk,
`ifdef PCS286_SIDI_CPU_16
 // Eight cycles of cpu_clk in three of clk: cpu_mark changes at the edges they
 // have in common, and cpu_ce is the clk cycle that ends at one.
 input wire cpu_mark,
 // pcs286_cpu_bridge start_in_ts.
 input wire start_in_ts,
`endif
`endif
 // Installed RAM in MiB when RUNTIME_RAM; ignored otherwise (2 MiB).
 input wire [2:0] ram_mib,
 input wire [15:0] external_irq,
 // DMA channel 1 of the I/O channel, for the sound card when
 // EXTERNAL_AUDIO_ENABLE: DRQ1 in; the DACK1 cycles out with their transfer
 // type and, for a read transfer, the memory byte; the card ends the cycle
 // with done and its byte for a write transfer (pcs286_at_devices).
 input wire drq1,output wire dack1_valid,output wire [1:0] dack1_type,output wire [7:0] dack1_wdata,
 input wire dack1_done,input wire [7:0] dack1_rdata,
 output wire pc_speaker,
 input wire external_nmi,external_rtc_nmi_mask,external_rtc_calendar_error,
 output wire vga_io_valid,vga_io_write,vga_io_word,output wire [15:0] vga_io_port,vga_io_wdata,
 input wire vga_io_ready,vga_io_rsp_valid,output wire vga_io_rsp_ready,
 input wire [15:0] vga_io_rdata,input wire [1:0] vga_io_error,
 input wire key_valid,output wire key_ready,input wire [7:0] key_data,
 // Host mouse movement (MOUSE_ENABLE; pcs286_at_devices).
 input wire mouse_event,input wire [2:0] mouse_buttons,input wire [8:0] mouse_dx,mouse_dy,
 input wire dev_valid,output wire dev_ready,input wire [2:0] dev_channel,
 input wire dev_to_memory,input wire [15:0] dev_wdata,
 output wire dev_rsp_valid,input wire dev_rsp_ready,output wire [15:0] dev_rdata,
 output wire [2:0] dev_error,output wire dev_tc,
 output wire backend_valid,input wire backend_ready,output wire backend_write,
 output wire [1:0] backend_target,output wire [23:0] backend_offset,output wire [7:0] backend_wdata,
 input wire backend_rsp_valid,output wire backend_rsp_ready,input wire backend_error,input wire [7:0] backend_rdata,
 // With BRIDGE_COMPACT 3: a word in one request (pcs286_memory_port).
 output wire backend_word,output wire [7:0] backend_wdata_high,input wire [7:0] backend_rdata_high,
 output wire cpu_halted,cpu_failed,output wire [15:0] cpu_ip,
 output wire a20_enabled,nmi_masked,rtc_calendar_error,
 // PVGA1A awake (102h bit 0): the board's video path answers only when set.
 output wire video_awake,
 output wire [31:0] cpu_reset_count,output wire refresh_granted,refresh_detect,
 input wire fdc_media_present,fdc_media_720,output wire fdc_media_valid,input wire fdc_media_ready,output wire [20:0] fdc_media_address,
 input wire fdc_media_rsp_valid,output wire fdc_media_rsp_ready,input wire [7:0] fdc_media_rdata,input wire fdc_media_error,
 // Motor and step pulses of drive A (pcs286_at_devices). io_write_taken: one
 // clock for each byte or word written to a port, on vga_io_port and
 // vga_io_wdata, for a card that only listens.
 output wire drive_motor,drive_step,io_write_taken,
 // Drive A write path: medium not write protected; byte stream of a sector being stored.
 input wire fdc_media_writable,output wire fdc_media_write,output wire [7:0] fdc_media_wdata,
 // Serial connector of the VL16C451 (pcs286_at_devices): {SIN, CTS~, DSR~, CD~, RI~}
 // in, {SOUT, RTS~, DTR~} out, line levels.
 input wire [4:0] serial_in,output wire [2:0] serial_out
);
 wire diag_protected,diag_fdc_read;wire [7:0] fault_opcode;
 wire cpu_hold,cpu_hlda,arbiter_idle,cpu_reset,reset_pending,host_failure,drain_ready,bridge_idle;
 wire cpu_run;
 wire [31:0] reset_count;
 wire intr,inta_ready,inta_valid,inta_phase,cpu_nmi;wire [7:0] vector;
 wire halted,fault,retired,shutdown,lock_active,overrun,bus_valid,ready,error;
 wire [127:0] regs;wire [63:0] segments;wire [23:0] csbase,address;
 wire [15:0] ip,flags,wd,rd;wire [1:0] phase,be;wire [2:0] kind;wire [31:0] retired_count;
 // The processor clock: cpu_ce is CLK2/2; the HT101A halves it with HISPEED
 // low, and during I/O bus cycles with HISPEED and IOHALFSP high (GC101 p.6,
 // p.7). Every CPU-side enable of the board is this one. The I/O cycle is
 // taken from a register: the CPU bus outputs depend on its clock enable.
 wire npx_busy286_n,npx_pereq,npx_peack_n,npx_irq13,npx_ready,npx_rsp_valid;wire [15:0] npx_rdata;
 wire hispeed,iohalfsp,board_cpu_ce;reg io_bus_cycle=0;
 always @(posedge clk)io_bus_cycle<=!reset&&bus_valid&&(kind==3'd3||kind==3'd4);
 palim_ht101a_speed speed(.clk(clk),.reset(reset),.ce_in(cpu_ce),.hispeed(hispeed),.iohalfsp(iohalfsp),
  .io_cycle(io_bus_cycle),.ce_out(board_cpu_ce));
 wire cpu_clock,cpu_enable,cpu_reset_n;
`ifdef PCS286_CPU_CLOCK_2X
 localparam CPU_CE_RATIO=8,CPU_RESET_CYCLES=16;
`ifdef PCS286_SIDI_CPU_16
 reg mark_seen=0,enable=0,running=0;reg [2:0] beat=0;
`else
 reg half=0,half_seen=0,enable=0,running=0;
`endif
 assign cpu_clock=cpu_clk;assign cpu_enable=enable;assign cpu_reset_n=running;
`ifdef PCS286_SIDI_CPU_16
 // beat: cycles of cpu_clk since the common edge. What clk gives in its third
 // cycle is taken at the seventh.
 always @(posedge cpu_clk)begin mark_seen<=cpu_mark;beat<=cpu_mark!=mark_seen?3'd1:beat+1'b1;enable<=board_cpu_ce&&beat==3'd6;if(beat==3'd6)running<=!cpu_reset;end
`else
 always @(posedge clk)half<=!half;
 // half differs from half_seen in the first cpu_clk cycle of a clk cycle.
 always @(posedge cpu_clk)begin half_seen<=half;enable<=board_cpu_ce&&half!=half_seen;running<=!cpu_reset;end
`endif
`else
 localparam CPU_CE_RATIO=4,CPU_RESET_CYCLES=4;
 assign cpu_clock=clk;assign cpu_enable=board_cpu_ce;assign cpu_reset_n=!cpu_reset;
`endif
 // The processor clock enable comes at most every fourth clock (CE_RATIO).
 // cpu_stop_debug is a passive observer; it never feeds the CPU or bus control.
 pcs286_palim286 #(.COMPACT_CPU(COMPACT_CPU),.CE_RATIO(CPU_CE_RATIO),.PREFETCH_ENABLE(MODE!=0),.WRITE_BUFFER_ENABLE(MODE!=0),.IU_ENABLE(MODE>=2),.SCHEDULE_ENABLE(MODE==3)) cpu(
  .stop_debug_o(cpu_stop_debug),.fault_opcode_o(fault_opcode),.protected_o(diag_protected),.clk_i(cpu_clock),.reset_n_i(cpu_reset_n),.cpu_ce_i(cpu_enable),.run_i(cpu_run),
  .test_load_i(1'b0),.test_regs_i(128'b0),.test_segments_i(64'b0),.test_csbase_i(24'b0),.test_ip_i(16'b0),.test_flags_i(16'b0),
  .regs_o(regs),.segments_o(segments),.csbase_o(csbase),.ip_o(ip),.flags_o(flags),.halted_o(halted),.fault_o(fault),
  .retired_o(retired),.retired_count_o(retired_count),.bus_valid_o(bus_valid),.bus_phase_o(phase),.bus_addr_o(address),
  .bus_wdata_o(wd),.bus_be_o(be),.bus_kind_o(kind),.ready_i(ready),.error_i(error),.bus_rdata_i(rd),
  .tck_i(1'b0),.trst_n_i(!cpu_reset),.capture_i(1'b0),.shift_i(1'b0),.update_i(1'b0),.tdi_i(1'b0),
  .tdo_o(),.trace_frozen_o(),.trace_count_o(),
  .intr_i(intr),.nmi_i(cpu_nmi),.intr_vector_i(vector),.inta_ready_i(inta_ready),.inta_valid_o(inta_valid),.inta_cycle_o(inta_phase),.timing_overrun_o(overrun),
  .lock_o(lock_active),.shutdown_o(shutdown),.drain_ready_o(drain_ready),
  // BUSY# from /BUSY286 of the GC101 and PEREQ/PEACK# from the 80287; with no
  // 80287 /BUSY286 stays high and PEREQ low. The 80286 ERROR input stays at
  // its pull-up: 80287 errors reach the CPU as IRQ13 (pcs286_npx).
  .busy_n_i(npx_busy286_n),.error_n_i(1'b1),.pereq_i(npx_pereq),.peack_n_o(npx_peack_n),.hold_i(cpu_hold),.hlda_o(cpu_hlda));
 // A bus cycle that the board ends with an error (an access it refuses)
 // stops the processor as a CPU fault does: the 80286 has no bus error input.
 reg bus_failed=0;
 always @(posedge clk)if(reset)bus_failed<=0;
  else if(board_cpu_ce&&bus_valid&&phase==2&&ready&&error)bus_failed<=1;
 wire a20,reset_level,irq1,keyboard_inhibited,cpu_reset_request,cpu_reset_hold;
 // RESETCPU requests come from the HT101A (devices, below).
 pcs286_cpu_control #(.RESET_CYCLES(CPU_RESET_CYCLES)) owner(.clk(clk),.board_reset(reset),.reset_request(cpu_reset_request),.reset_hold(cpu_reset_hold),.cpu_retired(retired),
  .cpu_halted(halted),.cpu_fault(fault||bus_failed),.cpu_shutdown(shutdown),.drain_ready(drain_ready&&bridge_idle&&arbiter_idle),
  .cpu_run(cpu_run),.cpu_reset(cpu_reset),.reset_pending(reset_pending),.reset_count(reset_count),.host_failure(host_failure));
 wire hold_ack;

 wire control_valid,control_ready,control_write,control_word,control_rsp_valid,control_rsp_ready;
 wire cpu_io_valid,cpu_io_ready,cpu_io_write,cpu_io_word,cpu_io_rsp_valid,cpu_io_rsp_ready;
 wire [15:0] cpu_io_port,cpu_io_wdata,cpu_io_rdata;wire [3:0] cpu_io_waits;wire [1:0] cpu_io_error;
 wire [15:0] control_port,control_wdata,control_rdata;wire [1:0] control_error;
 wire device_ready,device_rsp_valid,device_rsp_ready;wire [15:0] device_rdata;wire [1:0] device_error;
 // The external word-IO channel can also carry the optional ATA task file.
 // Its consumer owns IRQ14 and media; the default no-ATA composition is intact.
 wire video_selected=(VIDEO_ENABLE&&control_port>=16'h3b0&&control_port<=16'h3df)||
  (EXTERNAL_ATA_ENABLE&&((control_port>=16'h1f0&&control_port<=16'h1f7)||control_port==16'h3f6))||
  (EXTERNAL_RTC_ENABLE&&(control_port==16'h70||control_port==16'h71))||
  (EXTERNAL_AUDIO_ENABLE&&((control_port>=16'h220&&control_port<=16'h22f)||
   control_port==16'h388||control_port==16'h389||
   // EXTERNAL_AUDIO_ENABLE=2: a card that also takes 38Ah and 38Bh.
   (EXTERNAL_AUDIO_ENABLE==2&&control_port[15:1]==15'h01c5)))||
  (EXTERNAL_ADLIB_ENABLE&&control_port[15:1]==15'h01c4)||
  (EXTERNAL_CDROM_ENABLE&&(control_port[15:3]==13'h002e||control_port==16'h0376));
 wire diag_selected=DIAG_RESET!=0&&control_port[15:4]==12'h02e;
 wire diag_ready,diag_rsp_valid;wire [7:0] diag_rdata;
 // /NPCS (00F8h-00FFh, HT101A) selects the 80287 when one is fitted.
 wire npx_selected=NPX_PRESENT!=0&&control_port[15:3]==13'h001f;
 assign vga_io_valid=control_valid&&video_selected;assign vga_io_write=control_write;assign vga_io_word=control_word;
 assign io_write_taken=control_valid&&control_ready&&control_write;
 assign vga_io_port=control_port;assign vga_io_wdata=control_wdata;assign vga_io_rsp_ready=control_rsp_ready&&video_selected;
 assign control_ready=diag_selected?diag_ready:npx_selected?npx_ready:video_selected?vga_io_ready:device_ready;
 assign control_rsp_valid=diag_selected?diag_rsp_valid:npx_selected?npx_rsp_valid:video_selected?vga_io_rsp_valid:device_rsp_valid;
 reg [2:0] io_relaxed_count=0;reg [15:0] io_relaxed_port=0;
 // GUEST_SAFE: no I/O access of a program stops the machine. The 80286 has no
 // bus error input, so what the video, the cards or the fixed disk refuse, as a
 // byte of its 16-bit data register outside the ECC bytes, reads FFFFh and
 // writes nothing. The errors of the memory go their own way (backend_error).
 wire vga_refused=GUEST_SAFE&&vga_io_error!=0;
 wire device_relaxed=GUEST_SAFE&&!diag_selected&&!npx_selected&&(video_selected?vga_io_rsp_valid&&vga_io_rsp_ready&&vga_io_error!=0:device_rsp_valid&&device_rsp_ready&&device_error!=0);
 assign control_rdata=diag_selected?{8'h00,diag_rdata}:npx_selected?npx_rdata:video_selected?(vga_refused?16'hffff:vga_io_rdata):(GUEST_SAFE&&device_error==2'd1)?16'h00ff:device_rdata;
 assign control_error=diag_selected||npx_selected?2'd0:GUEST_SAFE?2'd0:video_selected?vga_io_error:device_error;
 assign device_rsp_ready=control_rsp_ready&&!video_selected&&!diag_selected&&!npx_selected;
 wire [7:0] ioc_selector,ioc_data,ioc_control,kbc_status,kbc_command,kbc_output,vendor_p2;wire [2:0] rsel;
 wire dma_pending,dma_grant,dma_valid,dma_ready,dma_word,dma_write,dma_rsp_valid,dma_rsp_ready;
 wire [31:0] dma_address;wire [15:0] dma_wdata,dma_rdata;wire [2:0] dma_error;
 // Bits12:5 expose the CPU's existing fault latch without a control path.
 assign diagnostic={32'hd2860001,dma_address,reset_count,io_relaxed_count,io_relaxed_port,fault_opcode,diag_protected,cpu_reset,reset_pending,diag_fdc_read,(dma_valid&&dma_ready&&dma_write&&!dma_word)};
 pcs286_cpu_bridge #(.RAM_MIB(2),.RUNTIME_RAM(RUNTIME_RAM),.CONTROL_IO_ENABLE(1),.DMA_ENABLE(1),.ALLOW_EXTERNAL(VIDEO_ENABLE),.EARLY_READY(BUS_EARLY_READY),.COMPACT(BRIDGE_COMPACT),.IO_WAIT_STATES(IO_WAIT_STATES)) bridge(
  .ram_mib(ram_mib),.rsel(rsel),.clk(clk),.reset(reset),.cpu_ce(board_cpu_ce),.bus_valid(bus_valid),.bus_phase(phase),.bus_be(be),.bus_address(address),
  .bus_wdata(wd),.bus_kind(kind),.io_waits(cpu_io_waits),.cpu_ready(ready),.cpu_error(error),.cpu_rdata(rd),.cpu_a20(a20),
  .lock_active(lock_active),.hold_request(1'b0),.hold_ack(hold_ack),.bridge_idle(bridge_idle),
  .backend_valid(backend_valid),.backend_ready(backend_ready),.backend_target(backend_target),.backend_offset(backend_offset),
  .backend_write(backend_write),.backend_wdata(backend_wdata),.backend_rsp_valid(backend_rsp_valid),
  .backend_rsp_ready(backend_rsp_ready),.backend_error(backend_error),.backend_rdata(backend_rdata),
  .backend_word(backend_word),
`ifdef PCS286_SIDI_CPU_16
  .start_in_ts(start_in_ts),
`endif
 .backend_wdata_high(backend_wdata_high),.backend_rdata_high(backend_rdata_high),
  .control_valid(cpu_io_valid),.control_ready(cpu_io_ready),.control_write(cpu_io_write),.control_word(cpu_io_word),
  .control_port(cpu_io_port),.control_wdata(cpu_io_wdata),.control_rsp_valid(cpu_io_rsp_valid),
  .control_rsp_ready(cpu_io_rsp_ready),.control_rdata(cpu_io_rdata),.control_error(cpu_io_error),
  .dma_valid(dma_valid),.dma_ready(dma_ready),.dma_word(dma_word),.dma_write(dma_write),.dma_address(dma_address),.dma_wdata(dma_wdata),
  .dma_rsp_valid(dma_rsp_valid),.dma_rsp_ready(dma_rsp_ready),.dma_rdata(dma_rdata),.dma_error(dma_error));
 // Word I/O to byte devices becomes two byte cycles in the production profile.
 // VGA and the ATA data register implement native words and bypass it.
 // So do the 80287 ports: the 80286 moves its command, address and operand
 // words to them as word cycles.
 wire cpu_io_native=(VIDEO_ENABLE&&cpu_io_port>=16'h3b0&&cpu_io_port<=16'h3df)||(EXTERNAL_ATA_ENABLE&&cpu_io_port==16'h1f0)||
  (EXTERNAL_CDROM_ENABLE&&cpu_io_port==16'h0170)||
  (NPX_PRESENT!=0&&cpu_io_port[15:3]==13'h001f);
 // Wait states of an I/O cycle (GC101 data sheet, February 1988): four (p.2);
 // one for a device that answers a 16-bit transfer with /IOCS16 (pin list).
 // A word for an 8-bit device is two byte cycles of six clocks in one
 // processor cycle: ten. The data sheet does not give this last number; it is
 // two of its byte cycles.
 assign cpu_io_waits=cpu_io_word?(cpu_io_native?4'd1:4'd10):4'd4;
 pcs286_io_word_split #(.ENABLE(GUEST_SAFE),.HELD(BRIDGE_COMPACT)) word_split(.clk(clk),.reset(reset),
  .up_valid(cpu_io_valid),.up_ready(cpu_io_ready),.up_write(cpu_io_write),.up_word(cpu_io_word),.up_native(cpu_io_native),
  .up_port(cpu_io_port),.up_wdata(cpu_io_wdata),.up_rsp_valid(cpu_io_rsp_valid),.up_rsp_ready(cpu_io_rsp_ready),
  .up_rdata(cpu_io_rdata),.up_error(cpu_io_error),
  .dn_valid(control_valid),.dn_ready(control_ready),.dn_write(control_write),.dn_word(control_word),
  .dn_port(control_port),.dn_wdata(control_wdata),.dn_rsp_valid(control_rsp_valid),.dn_rsp_ready(control_rsp_ready),
  .dn_rdata(control_rdata),.dn_error(control_error));
 always @(posedge clk)begin
  if(reset)begin io_relaxed_count<=0;io_relaxed_port<=0;end
  else if(device_relaxed)begin
   if(io_relaxed_count!=3'd7)io_relaxed_count<=io_relaxed_count+1'b1;
   io_relaxed_port<=control_port;
  end
 end
 wire refresh_pending,refresh_ack,refdet;wire [2:0] pit_out;
 wire rtc_irq,nmi_mask,calendar_error,device_nmi_mask,device_calendar_error,device_nmi;
 assign nmi_mask=EXTERNAL_RTC_ENABLE?external_rtc_nmi_mask:device_nmi_mask;
 assign calendar_error=EXTERNAL_RTC_ENABLE?external_rtc_calendar_error:device_calendar_error;
 // Functional board-level gate. Input is already synchronous to clk; the
 // CPU owns edge capture, pending state and IRET unblocking.
 // device_nmi is the HT101A NMI output (memory parity and I/O channel checks).
 // 80286 NMI input (data sheet 210253-018 p. 2-63): edge triggered after
 // internal synchronization; for proper recognition it must have been LOW
 // for at least four system clock cycles and then remain HIGH for at least
 // four, that is two processor clocks (board_cpu_ce) each way. Every rising
 // edge of the request (on clk) reaches the CPU as one such edge: a short
 // pulse is held HIGH for two processor clocks, and an edge that comes while
 // the input is HIGH takes it LOW for two processor clocks first. Edges
 // that come before the pending one is delivered make one edge, and a held
 // level stays HIGH: one edge.
 localparam [1:0] NMI_MIN_PCLK=2'd2;
 wire nmi_request=external_nmi&&!nmi_mask&&!cpu_reset||device_nmi&&!cpu_reset;
 reg nmi_request_q=0,nmi_edge=0,nmi_level=0;reg [1:0] nmi_run=NMI_MIN_PCLK;
 always @(posedge clk)if(reset||cpu_reset)begin nmi_request_q<=0;nmi_edge<=0;nmi_level<=0;nmi_run<=NMI_MIN_PCLK;end
  else begin
   nmi_request_q<=nmi_request;
   if(board_cpu_ce&&nmi_run>=NMI_MIN_PCLK&&(nmi_level?nmi_edge||!nmi_request:nmi_edge))begin
    nmi_level<=!nmi_level;nmi_run<=2'd1;
    // The edge stays pending through a LOW phase; it is delivered by the rise.
    nmi_edge<=nmi_level&&nmi_edge||nmi_request&&!nmi_request_q;
   end else begin
    if(board_cpu_ce&&nmi_run!=2'd3)nmi_run<=nmi_run+1'b1;
    if(nmi_request&&!nmi_request_q)nmi_edge<=1;
   end
  end
 assign cpu_nmi=nmi_level;
 wire [15:0] channel_dack_wdata;assign dack1_wdata=channel_dack_wdata[7:0];
 pcs286_at_arbiter arbiter(.clk(clk),.reset(reset),.cpu_ce(board_cpu_ce),.request_dma(dma_pending),.request_refresh(refresh_pending),
  .hold(cpu_hold),.hlda(cpu_hlda),.bridge_idle(bridge_idle),.cpu_reset(cpu_reset),.reset_pending(reset_pending||cpu_reset_request),.cpu_fault(host_failure),
  .idle(arbiter_idle),.grant_dma(dma_grant),.refresh_ack(refresh_ack),.refdet(refdet));
 pcs286_at_devices #(.MOUSE_ENABLE(MOUSE_ENABLE),.DRIVE_EVENTS(DRIVE_EVENTS),.SLOW_ENGINE(SLOW_ENGINE),.DEVICES_COMPACT(DEVICES_COMPACT),.LPT_BIDEN(LPT_BIDEN),.KEYBOARD_REPLY_PRIORITY(KEYBOARD_REPLY_PRIORITY),.KEYBOARD_POR_TICKS(KEYBOARD_POR_TICKS),.KEYBOARD_BAT_TICKS(KEYBOARD_BAT_TICKS),.KEYBOARD_COMPACT(KEYBOARD_COMPACT),.IO_HOLES_FF(IO_HOLES_FF),.FDC_ENABLE(FDC_ENABLE),.FDC_DRIVE_A(FDC_DRIVE_A),.RTC_ENABLE(!EXTERNAL_RTC_ENABLE),.KBC_83_COMPAT(KBC_83_COMPAT),.PIC_OPTIONAL_ICW4(PIC_OPTIONAL_ICW4),.KBC_INDEPENDENT_INPUT(KBC_INDEPENDENT_INPUT),.GUEST_SAFE(GUEST_SAFE),.CHANNEL_DMA(EXTERNAL_AUDIO_ENABLE?8'h02:8'h00)) devices(.hispeed(hispeed),.iohalfsp(iohalfsp),.serial_in(serial_in),.serial_out(serial_out),.video_awake(video_awake),.rsel(rsel),.pc_speaker(pc_speaker),.channel_drq({6'b0,drq1,1'b0}),.channel_dack_valid(dack1_valid),.channel_dack_channel(),.channel_dack_type(dack1_type),.channel_dack_wdata(channel_dack_wdata),
  .channel_dack_done(dack1_done),.channel_dack_rdata({8'hff,dack1_rdata}),.fdc_read_o(diag_fdc_read),.clk(clk),.reset(reset),.service_tick(service_tick),.pit_tick(pit_tick),.rtc_tick(rtc_tick),
  .drive_motor(drive_motor),.drive_step(drive_step),
  .fdc_media_present(fdc_media_present),.fdc_media_720(fdc_media_720),.fdc_media_valid(fdc_media_valid),.fdc_media_ready(fdc_media_ready),.fdc_media_address(fdc_media_address),
  .fdc_media_rsp_valid(fdc_media_rsp_valid),.fdc_media_rsp_ready(fdc_media_rsp_ready),.fdc_media_rdata(fdc_media_rdata),.fdc_media_error(fdc_media_error),.fdc_media_writable(fdc_media_writable),.fdc_media_write(fdc_media_write),.fdc_media_wdata(fdc_media_wdata),
  .req_valid(control_valid&&!video_selected&&!diag_selected&&!npx_selected),.req_ready(device_ready),.req_write(control_write),.req_word(control_word),.req_debug(1'b0),
  .req_port(control_port),.req_wdata(control_wdata),.rsp_valid(device_rsp_valid),.rsp_ready(device_rsp_ready),.rsp_rdata(device_rdata),.rsp_error(device_error),
  .external_irq(external_irq|{2'b0,npx_irq13,13'b0}),.intr(intr),.inta_strobe(inta_valid&&board_cpu_ce),.inta_phase(inta_phase),.inta_ready(inta_ready),.vector(vector),
  .key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),
  .mouse_event(mouse_event),.mouse_buttons(mouse_buttons),.mouse_dx(mouse_dx),.mouse_dy(mouse_dy),.a20(a20),.reset_level(reset_level),.irq1(irq1),
  .cpu_halted(halted),.cpu_shutdown(shutdown),.cpu_reset_request(cpu_reset_request),.cpu_reset_hold(cpu_reset_hold),
  .rtc_irq(rtc_irq),.nmi_mask(device_nmi_mask),.chip_nmi(device_nmi),.calendar_error(device_calendar_error),.pit_out(pit_out),.refresh_pending(refresh_pending),.refresh_ack(refresh_ack),.refdet(refdet),
  .dev_valid(dev_valid),.dev_ready(dev_ready),.dev_channel(dev_channel),.dev_to_memory(dev_to_memory),.dev_wdata(dev_wdata),
  .dev_rsp_valid(dev_rsp_valid),.dev_rsp_ready(dev_rsp_ready),.dev_rdata(dev_rdata),.dev_error(dev_error),.dev_tc(dev_tc),
  .dma_pending(dma_pending),.dma_grant(dma_grant),.dma_valid(dma_valid),.dma_ready(dma_ready),.dma_word(dma_word),.dma_write(dma_write),
  .dma_address(dma_address),.dma_wdata(dma_wdata),.dma_rsp_valid(dma_rsp_valid),.dma_rsp_ready(dma_rsp_ready),.dma_rdata(dma_rdata),.dma_error(dma_error),
  // Channel 1 state for board logic; no board device uses it.
  .dma1_enabled(),.dma1_to_memory());
 // The 80287 and the GC101 functions around it. F0h and F1h stay with the
 // HT101A decode (byte writes accepted, reads FFh); the byte writes it accepts
 // there clear the busy latch (F0h) and reset the 80287 (F1h).
 wire npx_control_write=control_valid&&control_ready&&control_write&&!control_word&&!video_selected&&!diag_selected;
 generate if(NPX_PRESENT!=0)begin:npx
 pcs286_npx #(.CE_RATIO(4)) socket(.clk(clk),.reset(reset),.cpu_ce(board_cpu_ce),
  .sel(npx_selected),.io_valid(control_valid),.io_write(control_write),.io_word(control_word),.io_port(control_port[2:0]),.io_wdata(control_wdata),
  .ready(npx_ready),.rsp_valid(npx_rsp_valid),.rsp_ready(control_rsp_ready),.rdata(npx_rdata),
  .clear_busy(npx_control_write&&control_port==16'h00f0),.reset_287(npx_control_write&&control_port==16'h00f1),
  .busy286_n(npx_busy286_n),.pereq(npx_pereq),.peack_n(npx_peack_n),.irq13(npx_irq13),
  .npx_busy_n(),.npx_error_n(),.npx_protocol_fault());
 end else begin:no_npx
 assign npx_ready=0;assign npx_rsp_valid=0;assign npx_rdata=16'hffff;
 assign npx_busy286_n=1;assign npx_pereq=0;assign npx_irq13=0;
 wire unused_npx=^{npx_peack_n,npx_control_write};
 end endgenerate
 generate if(DIAG_RESET!=0)begin:diag_reset
 pcs286_diag_reset recorder(.clk(clk),.reset(reset),.cpu_reset(cpu_reset),.shutdown(shutdown),.rc(reset_level),.pe(diag_protected),.halted(halted),
  .cs(segments[31:16]),.ip(ip),.csbase(csbase),.opcode(fault_opcode),.reset_count(reset_count),
  .io_valid(control_valid),.io_ready(control_ready),.io_write(control_write),.io_port(control_port[2:0]),.io_wdata(control_wdata),
  .io_rsp_valid(control_rsp_valid),.io_rsp_ready(control_rsp_ready),.io_rdata(control_rdata),
  .sel(diag_selected),.ready(diag_ready),.rsp_valid(diag_rsp_valid),.rsp_ready(control_rsp_ready),.rdata(diag_rdata));
 end else begin:no_diag_reset
 assign diag_ready=0;assign diag_rsp_valid=0;assign diag_rdata=0;
 end endgenerate
 assign cpu_halted=halted;assign cpu_failed=fault||bus_failed||host_failure||overrun; // a shutdown resets the CPU (HT101A RESETCPU)
 assign cpu_ip=ip;
 assign cpu_debug={regs,segments,csbase,ip,flags,retired_count,address,kind,phase,be,
  bus_valid,ready,error,cpu_reset,cpu_run,halted,fault,shutdown,overrun};
 assign bus_debug={control_port,control_wdata,control_rdata,vector,
  control_valid,control_ready,control_write,control_word,control_rsp_valid,control_rsp_ready,control_error,
  backend_offset,backend_wdata,backend_rdata,
  backend_valid,backend_ready,backend_write,backend_rsp_valid,backend_rsp_ready,backend_error,backend_target,
  intr,inta_valid,inta_phase,inta_ready,board_cpu_ce,cpu_run,cpu_reset,reset_pending,
  a20,nmi_mask,lock_active,cpu_hold,cpu_hlda,hold_ack,diag_fdc_read,diag_protected};
 assign a20_enabled=a20;assign nmi_masked=nmi_mask;assign rtc_calendar_error=calendar_error;
 assign cpu_reset_count=reset_count;assign refresh_granted=refresh_ack;assign refresh_detect=refdet;
endmodule
