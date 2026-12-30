// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit).
// PCS 286 system board devices on the I/O channel, with native tick inputs.
`timescale 1ns/1ps
module pcs286_at_devices #(parameter IO_HOLES_FF=0,FDC_ENABLE=0,FDC_DRIVE_A=0,RTC_ENABLE=1,KBC_83_COMPAT=0,PIC_OPTIONAL_ICW4=0,KBC_INDEPENDENT_INPUT=0,KEYBOARD_REPLY_PRIORITY=0,
 // Keyboard power-on test and BAT in service ticks (IBM 6183355 p.4-39);
 // short test benches may shorten them.
 KEYBOARD_POR_TICKS=150000,KEYBOARD_BAT_TICKS=300000,KEYBOARD_COMPACT=0,
 // A PS/2 mouse on the keyboard controller's auxiliary port, its interrupt
 // on IRQ12 (board option; docs/kbc8042-integration.md). Without it nothing
 // is connected to the auxiliary port and IRQ12 stays with external_irq.
 MOUSE_ENABLE=0,
 // Devices on one microcontroller (pcs286_slow_devices) instead of a module
 // each: 1 the keyboard controller, IOC02, keyboard and mouse; 2 also the
 // floppy controller. The host
 // keyboard and mouse then come as bytes on key_data, their kind on
 // mouse_buttons[1:0] (input_kind there); the other mouse inputs are not used.
 SLOW_ENGINE=0,
 // VL16C451 BIDEN (pin 1), a board strap: with it low PD7-PD0 are inputs
 // only after control bit 5 = 0 and I/O select AAh, with it high whenever
 // control bit 5 = 0 (LD1107 data sheet p.2-13). The PCS 286 level is not
 // documented (#68); low is the reading of the pin-compatible TL16C451,
 // whose pin 1 (LPTOE) is "usually tied low for printer operation".
 LPT_BIDEN=0,
 // 1: drive_motor and drive_step from pcs286_wd37c65_floppy (SLOW_ENGINE 0).
 DRIVE_EVENTS=0,
 // 1: the variants of the HT101A functions with fewer registers (palim_ht101a).
 DEVICES_COMPACT=0,
 // Production profile for the contained chips. Remaining refusals are still
 // reported here; pcs286_system owns the guest-visible policy.
 GUEST_SAFE=0,
 // DMA channels whose DRQ and DACK lines go to a card on the I/O channel
 // (channel_* ports), one bit per channel; their units are refused on the
 // device port.
 parameter [7:0] CHANNEL_DMA=8'h00)(input wire clk,reset,service_tick,pit_tick,rtc_tick,
 input wire req_valid,output wire req_ready,input wire req_write,req_word,req_debug,
 input wire [15:0] req_port,req_wdata,output wire rsp_valid,input wire rsp_ready,
 output wire [15:0] rsp_rdata,output wire [1:0] rsp_error,
 input wire [15:0] external_irq,output wire intr,input wire inta_strobe,inta_phase,output wire inta_ready,output wire [7:0] vector,
 input wire key_valid,output wire key_ready,input wire [7:0] key_data,
 // Host mouse movement for the PS/2 mouse (MOUSE_ENABLE): one-clock event
 // with the buttons {middle, right, left} and the 9-bit movement since the
 // previous event (pcs286_ps2_mouse). Ignored without the mouse.
 input wire mouse_event,input wire [2:0] mouse_buttons,input wire [8:0] mouse_dx,mouse_dy,
 output wire a20,reset_level,irq1,rtc_irq,nmi_mask,chip_nmi,calendar_error,
 // HT101A RESETCPU: the CPU's halt/shutdown status in, the request and hold out.
 input wire cpu_halted,cpu_shutdown,output wire cpu_reset_request,cpu_reset_hold,
 output wire [2:0] rsel, // HT101A RSEL2..0: keyboard controller P2 bits 7, 2, 4
 // HT101A HISPEED and IOHALFSP: keyboard controller P2 bit 1, inverted, and
 // bit 0. BIOS 1.42 writes CMOS 93h bits 5-4 to P2 bits 1-0 (F000:43BE) and
 // names the values 12/12, 12/6 and 6/6 (F000:1EDC, table at F000:27C2):
 // 00 full speed, 01 I/O at half speed, 10 CPU at half speed.
 output wire hispeed,iohalfsp,
 output wire [2:0] pit_out,output wire pc_speaker,
 // Channel 1 state from palim_ht101a (not chip pins); no board device uses it.
 output wire dma1_enabled,dma1_to_memory,
 // I/O channel DMA (IBM 5170 Technical Reference 6183355 p.1-34, 1-35): the
 // cards' DRQ lines in; a DACK cycle of one of their channels out, with its
 // transfer type and, for a read transfer, the memory byte; the card ends
 // the cycle with done (I/O CH RDY, p.1-33) and its byte for a write transfer.
 input wire [7:0] channel_drq,
 output wire channel_dack_valid,output wire [2:0] channel_dack_channel,output wire [1:0] channel_dack_type,output wire [15:0] channel_dack_wdata,
 input wire channel_dack_done,input wire [15:0] channel_dack_rdata,
 output wire refresh_pending,input wire refresh_ack,input wire refdet,
 input wire dev_valid,output wire dev_ready,input wire [2:0] dev_channel,input wire dev_to_memory,input wire [15:0] dev_wdata,
 output wire dev_rsp_valid,input wire dev_rsp_ready,output wire [15:0] dev_rdata,output wire [2:0] dev_error,output wire dev_tc,
 output wire dma_pending,input wire dma_grant,
 output wire dma_valid,input wire dma_ready,output wire dma_word,dma_write,output wire [31:0] dma_address,output wire [15:0] dma_wdata,
 input wire dma_rsp_valid,output wire dma_rsp_ready,input wire [15:0] dma_rdata,input wire [2:0] dma_error,
 output wire fdc_read_o,input wire fdc_media_present,fdc_media_720,output wire fdc_media_valid,input wire fdc_media_ready,output wire [20:0] fdc_media_address,
 input wire fdc_media_rsp_valid,output wire fdc_media_rsp_ready,input wire [7:0] fdc_media_rdata,input wire fdc_media_error,
 // Motor and step pulses of drive A, with SLOW_ENGINE 2 (pcs286_slow_devices).
 output wire drive_motor,drive_step,
 input wire fdc_media_writable,output wire fdc_media_write,output wire [7:0] fdc_media_wdata,
 // Serial connector of the VL16C451, line levels: {SIN, CTS~, DSR~, CD~, RI~}
 // in, {SOUT, RTS~, DTR~} out (SIN and SOUT 1 = mark, the modem lines active low).
 input wire [4:0] serial_in,output wire [2:0] serial_out,
 // PVGA1A awake: 102h bit 0 (PVGA1A data sheet p.19-96). Clear, the chip
 // answers only its setup ports.
 output wire video_awake);
 // With SLOW_ENGINE the modules it replaces stay in reset, without inputs.
 localparam MODULES=SLOW_ENGINE==0;
 wire slow_idle,slow_done,slow_a20,slow_reset,slow_irq1,slow_irq12,slow_key_ready,slow_irq6,slow_dreq,slow_dack_done;
 wire [7:0] slow_data,slow_p2,slow_dack_rdata;
 wire slow_media_valid,slow_media_write,slow_media_rsp_ready;wire [20:0] slow_media_address;wire [7:0] slow_media_wdata;
 reg active=0,legacy_reply=0;reg [15:0] saved_data=0;reg [1:0] saved_error=0;
 // Port 61h, the timer 2 and speaker gates and the refresh request are HT101A
 // functions in palim_ht101a_misc (instance ht101a.misc, below).
 wire [7:0] port61_rdata;
 // Port decode with its sources: pcs286_io_decode (docs/io-decode-integration.md).
 wire legacy,sel_pic,sel_pit,sel_dma,sel_rtc,sel_p61,sel_npx_absent,sel_lpt,sel_com,sel_video_setup,sel_fdc,sel_fdc_open,claimed_elsewhere,unclaimed_io;
 // The system board ports come from the HT101A (ht101a, below).
 wire cs_dma,cs_pic,cs_pit,cs_8042,cs_port61,cs_rtc,cs_npx_control,unused_cs_npx;
 pcs286_io_decode #(.FDC_ENABLE(FDC_ENABLE)) decode(.port(req_port),.write(req_write),
  .cs_dma(cs_dma),.cs_pic(cs_pic),.cs_pit(cs_pit),.cs_8042(cs_8042),.cs_port61(cs_port61),.cs_rtc(cs_rtc),.cs_npx_control(cs_npx_control),
  .kbc_ioc(legacy),.pic(sel_pic),.pit(sel_pit),.dma(sel_dma),.rtc(sel_rtc),
  .port61(sel_p61),.npx_absent(sel_npx_absent),.lpt(sel_lpt),.com(sel_com),.video_setup(sel_video_setup),.fdc(sel_fdc),.fdc_open(sel_fdc_open),
  .claimed_elsewhere(claimed_elsewhere),.hole(unclaimed_io));
 wire lready,lvalid;wire [15:0] ldata;wire [1:0] lerror;
 wire fdc_io_ready;reg fdc_wait=0;
 // The 8259A pair, the 8254 and the 8237A pair answer a byte access later,
 // as the floppy controller.
 wire pic_idle,pic_done;reg pic_wait=0;
 wire pit_idle,pit_done;reg pit_wait=0;
 wire dma_idle,dma_done;reg dma_wait=0;
 // The VL16C451 answers a byte access a few clocks later.
 wire sio_idle,sio_done;reg sio_wait=0;
 assign req_ready=!reset&&!active&&(legacy&&MODULES?lready:!(pit_tick||rtc_tick)&&(!legacy||slow_idle))&&(!sel_fdc||fdc_io_ready)&&(!sel_pic||pic_idle)&&(!sel_pit||pit_idle)&&(!sel_dma||dma_idle)&&(!(sel_lpt||sel_com)||sio_idle);
 assign rsp_valid=!reset&&active&&!fdc_wait&&!pic_wait&&!pit_wait&&!dma_wait&&!sio_wait&&(legacy_reply?lvalid:1'b1);
 assign rsp_rdata=legacy_reply?ldata:saved_data;assign rsp_error=legacy_reply?lerror:saved_error;
 wire accept=req_valid&&req_ready;
 wire kbc_a20,kbc_reset,kbc_irq1,kbc_irq12,keyboard_event_ready;
 assign a20=MODULES?kbc_a20:slow_a20;assign reset_level=MODULES?kbc_reset:slow_reset;
 assign irq1=MODULES?kbc_irq1:slow_irq1;assign key_ready=MODULES?keyboard_event_ready:slow_key_ready;
 wire k_rx_valid,k_rx_ready,k_tx_valid,k_tx_ready,inhibited;wire [7:0] k_rx_data,k_tx_data;
 wire a_rx_valid,a_rx_ready,a_tx_valid,a_tx_ready,aux_inhibited,irq12;wire [7:0] a_rx_data,a_tx_data;
 wire [7:0] s0,s1,s2,s3,s4,s5,kbc_p2,s6;
 assign irq12=MODULES?kbc_irq12:slow_irq12;assign s6=MODULES?kbc_p2:slow_p2;
 assign rsel={s6[7],s6[2],s6[4]};assign hispeed=!s6[1];assign iohalfsp=s6[0];wire scanning;wire [2:0] leds;
 pcs286_io_control #(.GUEST_SAFE(GUEST_SAFE),.KEYBOARD_ENABLE(1),.KBC_83_COMPAT(KBC_83_COMPAT),.KBC_INDEPENDENT_INPUT(KBC_INDEPENDENT_INPUT),.AUX_ENABLE(MOUSE_ENABLE)) control(.clk(clk),.reset(reset||!MODULES),.service_tick(service_tick),
  .req_valid(req_valid&&!active&&legacy&&MODULES),.req_ready(lready),.req_write(req_write),.req_word(req_word),.req_debug(req_debug),
  .req_port(req_port),.req_wdata(req_wdata),.rsp_valid(lvalid),.rsp_ready(active&&legacy_reply&&rsp_ready),.rsp_rdata(ldata),.rsp_error(lerror),
  .a20(kbc_a20),.reset_level(kbc_reset),.irq1(kbc_irq1),.irq12(kbc_irq12),.keyboard_inhibited(inhibited),.aux_inhibited(aux_inhibited),
  .ioc_selector(s0),.ioc_data(s1),.ioc_control(s2),.kbc_status(s3),.kbc_command(s4),.kbc_output(s5),.vendor_p2(kbc_p2),
  .keyboard_rx_valid(k_rx_valid),.keyboard_rx_data(k_rx_data),.keyboard_rx_ready(k_rx_ready),
  .keyboard_tx_valid(k_tx_valid),.keyboard_tx_data(k_tx_data),.keyboard_tx_ready(k_tx_ready),
  .aux_rx_valid(a_rx_valid),.aux_rx_data(a_rx_data),.aux_rx_ready(a_rx_ready),
  .aux_tx_valid(a_tx_valid),.aux_tx_data(a_tx_data),.aux_tx_ready(a_tx_ready));
 generate if(MOUSE_ENABLE&&MODULES)begin:mouse
  pcs286_ps2_mouse device(.clk(clk),.reset(reset),.tick(service_tick),.inhibited(aux_inhibited),
   .command_valid(a_tx_valid),.command_ready(a_tx_ready),.command_data(a_tx_data),
   .event_valid(mouse_event),.event_buttons(mouse_buttons),.event_dx(mouse_dx),.event_dy(mouse_dy),
   .data_valid(a_rx_valid),.data_ready(a_rx_ready),.data(a_rx_data),.reporting());
 end else begin:no_mouse
  assign a_rx_valid=1'b0;assign a_rx_data=8'h00;assign a_tx_ready=1'b0;
 end endgenerate
 pcs286_keyboard_select #(.PRIORITY_RESPONSES(KEYBOARD_REPLY_PRIORITY),.POR_TICKS(KEYBOARD_POR_TICKS),.BAT_TICKS(KEYBOARD_BAT_TICKS),.COMPACT(KEYBOARD_COMPACT)) keyboard(.clk(clk),.reset(reset||!MODULES),.tick(service_tick),.inhibited(inhibited),
  .command_valid(k_tx_valid),.command_ready(k_tx_ready),.command_data(k_tx_data),
  .event_valid(key_valid&&MODULES),.event_ready(keyboard_event_ready),.event_data(key_data),.data_valid(k_rx_valid),.data_ready(k_rx_ready),.data(k_rx_data),.scanning(scanning),.leds(leds));
 wire [7:0] pic_data,pit_data,rtc_data,dma_data;wire [1:0] pic_error,pit_error,rtc_error,dma_io_error;
 wire [7:0] sio_data;wire sio_irq4,sio_irq7;
 wire [7:0] video_setup_data,video_select;wire [1:0] video_setup_error;
 // Video setup ports 46E8h and 102h (pcs286_video_setup).
 pcs286_video_setup video_setup(.clk(clk),.reset(reset),.access(accept&&sel_video_setup),
  .writing(req_write),.word_access(req_word),.debug_access(req_debug),.port(req_port),.wdata(req_wdata[7:0]),
  .rdata(video_setup_data),.error(video_setup_error),.setup_latch(),.select_latch(video_select));
 assign video_awake=video_select[0];
 // Serial and parallel ports (palim_vl16c451): IRQ4 and IRQ7. Byte accesses
 // reach the chip; word and debug accesses are refused below (reads of the
 // receive buffer, ISR, LSR, MSR and printer status have side effects).
 // Nothing is plugged into the two connectors: the serial input at mark,
 // the modem inputs inactive, and no printer (status DFh: not busy, ACK~
 // high, no paper error, selected, no error).
 wire sio_access=accept&&!req_word&&!req_debug&&(sel_lpt||sel_com);
 pcs286_vl16c451_ports #(.BIDEN(LPT_BIDEN)) serial_parallel(.clk(clk),.reset(reset),
  .access(sio_access),.writing(req_write),.printer(sel_lpt),.address(req_port[2:0]),.wdata(req_wdata[7:0]),
  .idle(sio_idle),.done(sio_done),.rdata(sio_data),.irq4(sio_irq4),.irq7(sio_irq7),
  .sin(serial_in[4]),.cts_n(serial_in[3]),.dsr_n(serial_in[2]),.cd_n(serial_in[1]),.ri_n(serial_in[0]),
  .sout(serial_out[2]),.rts_n(serial_out[1]),.dtr_n(serial_out[0]),
  .pd_out(),.pd_oe(),.pd_ext(8'hff),.strobe_n(),.autofdxt_n(),.init_n(),.slctin_n(),
  .strobe_n_ext(1'b1),.autofdxt_n_ext(1'b1),.init_n_ext(1'b1),.slctin_n_ext(1'b1),
  .busy(1'b0),.ack_n(1'b1),.pe(1'b0),.slct(1'b1),.error_n(1'b1));
 wire [7:0] fdc_data;wire fdc_done,fdc_irq,fdc_dreq,fdc_transfer;
 // A floppy DMA transfer in progress, from the controller's main status.
 assign fdc_read_o=fdc_transfer;
 // DMA cycles: DACK2 goes to the floppy controller when it is fitted, the
 // DACK of a CHANNEL_DMA channel to the I/O channel, every other channel to
 // the device port of pcs286_system. The end of a cycle goes to the
 // controller and the device port.
 wire cycle_valid,cycle_done,end_valid,end_tc;wire [2:0] cycle_channel,end_channel,end_error;wire [1:0] cycle_type;
 wire [15:0] cycle_wdata,cycle_rdata,port_cycle_rdata;wire port_cycle_done,fdc_dack_done;wire [7:0] fdc_dack_rdata,port_dreq;
 wire fdc_cycle=FDC_ENABLE&&cycle_channel==3'd2;
 wire channel_cycle=!fdc_cycle&&CHANNEL_DMA[cycle_channel];
 assign channel_dack_valid=cycle_valid&&channel_cycle;assign channel_dack_channel=cycle_channel;
 assign channel_dack_type=cycle_type;assign channel_dack_wdata=cycle_wdata;
 assign cycle_done=fdc_cycle?fdc_dack_done:channel_cycle?channel_dack_done:port_cycle_done;
 assign cycle_rdata=fdc_cycle?{8'hff,fdc_dack_rdata}:channel_cycle?channel_dack_rdata:port_cycle_rdata;
 // Byte accesses reach the chip; word and debug accesses are refused below.
 wire fdc_access=accept&&sel_fdc&&!req_word&&!req_debug;
 wire slow_access=!MODULES&&accept&&legacy&&!req_word&&!(req_write&&req_debug);
 // The board's WD37C65 floppy controller (palim_wd37c65). FDC_DRIVE_A
 // connects drive A to the media service; without it the drive bay is empty.
 wire fdc_motor,fdc_step;
 generate if(FDC_ENABLE&&SLOW_ENGINE<2)begin:fdc_board
  pcs286_wd37c65_floppy #(.DRIVE_A(FDC_DRIVE_A),.DRIVE_EVENTS(DRIVE_EVENTS)) floppy(.drive_motor(fdc_motor),.drive_step(fdc_step),.clk(clk),.reset(reset),
   .access(fdc_access),.writing(req_write),.address(req_port[2:0]),.wdata(req_wdata[7:0]),
   .idle(fdc_io_ready),.done(fdc_done),.rdata(fdc_data),.irq(fdc_irq),.dreq(fdc_dreq),.transfer(fdc_transfer),
   .dack_valid(cycle_valid&&fdc_cycle),.dack_type(cycle_type),.dack_wdata(cycle_wdata[7:0]),.dack_done(fdc_dack_done),.dack_rdata(fdc_dack_rdata),
   .dack_end(end_valid&&end_channel==3'd2),.dack_tc(end_tc),
   .media_present(fdc_media_present),.media_720(fdc_media_720),.media_writable(fdc_media_writable),
   .media_valid(fdc_media_valid),.media_ready(fdc_media_ready),.media_address(fdc_media_address),.media_write(fdc_media_write),.media_wdata(fdc_media_wdata),
   .media_rsp_valid(fdc_media_rsp_valid),.media_rsp_ready(fdc_media_rsp_ready),.media_rdata(fdc_media_rdata),.media_error(fdc_media_error));
 end else if(FDC_ENABLE)begin:slow_fdc
  assign fdc_motor=0;assign fdc_step=0;
  assign fdc_io_ready=slow_idle;assign fdc_done=slow_done;assign fdc_data=slow_data;assign fdc_transfer=0;
  assign fdc_irq=slow_irq6;assign fdc_dreq=slow_dreq;assign fdc_dack_done=slow_dack_done;assign fdc_dack_rdata=slow_dack_rdata;
  assign fdc_media_valid=slow_media_valid;assign fdc_media_address=slow_media_address;assign fdc_media_write=slow_media_write;
  assign fdc_media_wdata=slow_media_wdata;assign fdc_media_rsp_ready=slow_media_rsp_ready;
 end else begin:no_fdc
  assign fdc_motor=0;assign fdc_step=0;
  assign fdc_data=8'hff;assign fdc_done=0;assign fdc_irq=0;assign fdc_dreq=0;assign fdc_transfer=0;
  assign fdc_dack_done=0;assign fdc_dack_rdata=8'hff;
  assign fdc_io_ready=1;assign fdc_media_valid=0;assign fdc_media_address=0;assign fdc_media_rsp_ready=0;assign fdc_media_write=0;assign fdc_media_wdata=0;
 end endgenerate
 generate if(!MODULES)begin:slow
  localparam SLOW_FDC=FDC_ENABLE!=0&&SLOW_ENGINE==2;
  pcs286_slow_devices #(.FDC_ENABLE(SLOW_FDC)) devices(.clk(clk),.reset(reset),.service_tick(service_tick),
   .access(slow_access||SLOW_FDC&&fdc_access),.writing(req_write),.debug(req_debug),.floppy(SLOW_FDC&&!legacy),.address(req_port[3:0]),.wdata(req_wdata[7:0]),
   .idle(slow_idle),.done(slow_done),.rdata(slow_data),
   .a20(slow_a20),.reset_level(slow_reset),.irq1(slow_irq1),.irq12(slow_irq12),.p2(slow_p2),
   .input_valid(key_valid),.input_ready(slow_key_ready),.input_kind(mouse_buttons[1:0]),.input_data(key_data),
   .irq6(slow_irq6),.dreq(slow_dreq),.drive_motor(drive_motor),.drive_step(drive_step),
   .dack_valid(cycle_valid&&fdc_cycle),.dack_type(cycle_type),.dack_wdata(cycle_wdata[7:0]),.dack_done(slow_dack_done),.dack_rdata(slow_dack_rdata),
   .dack_end(end_valid&&end_channel==3'd2),.dack_tc(end_tc),
   .media_present(fdc_media_present&&FDC_DRIVE_A!=0),.media_720(fdc_media_720),.media_writable(fdc_media_writable),
   .media_valid(slow_media_valid),.media_ready(fdc_media_ready),.media_address(slow_media_address),.media_write(slow_media_write),.media_wdata(slow_media_wdata),
   .media_rsp_valid(fdc_media_rsp_valid),.media_rsp_ready(slow_media_rsp_ready),.media_rdata(fdc_media_rdata),.media_error(fdc_media_error));
 end else begin:modules_only
  assign drive_motor=fdc_motor;assign drive_step=fdc_step;
  assign slow_idle=1;assign slow_done=0;assign slow_data=0;assign slow_a20=1;assign slow_reset=0;assign slow_irq1=0;assign slow_irq12=0;
  assign slow_p2=8'hff;assign slow_key_ready=0;assign slow_irq6=0;assign slow_dreq=0;assign slow_dack_done=0;assign slow_dack_rdata=8'hff;
  assign slow_media_valid=0;assign slow_media_write=0;assign slow_media_rsp_ready=0;assign slow_media_address=0;assign slow_media_wdata=0;
 end endgenerate
 pcs286_dma_device_port #(.RESERVED_CHANNELS(CHANNEL_DMA|(FDC_ENABLE?8'h04:8'h00))) device_port(.clk(clk),.reset(reset),
  .dev_valid(dev_valid),.dev_ready(dev_ready),.dev_channel(dev_channel),.dev_to_memory(dev_to_memory),.dev_wdata(dev_wdata),
  .dev_rsp_valid(dev_rsp_valid),.dev_rsp_ready(dev_rsp_ready),.dev_rdata(dev_rdata),.dev_error(dev_error),.dev_tc(dev_tc),
  .dreq(port_dreq),.cycle_valid(cycle_valid&&!fdc_cycle&&!channel_cycle),.cycle_channel(cycle_channel),.cycle_type(cycle_type),.cycle_wdata(cycle_wdata),
  .cycle_done(port_cycle_done),.cycle_rdata(port_cycle_rdata),
  .end_valid(end_valid),.end_channel(end_channel),.end_tc(end_tc),.end_error(end_error));
 wire [7:0] dreq=port_dreq|{5'b0,FDC_ENABLE!=0&&fdc_dreq,2'b0}|(channel_drq&CHANNEL_DMA&~(FDC_ENABLE?8'h04:8'h00));
 wire [15:0] irqs=external_irq|{7'b0,rtc_irq,6'b0,irq1,pit_out[0]}|(FDC_ENABLE?{9'b0,fdc_irq,6'b0}:16'b0)|{8'b0,sio_irq7,2'b0,sio_irq4,4'b0}|
  (MOUSE_ENABLE?{3'b0,irq12,12'b0}:16'b0);
 // HT101A functions: two 8259A, 8254, two 8237A with the 74LS612, and the
 // misc shell (port 61h, speaker and timer 2 gates, refresh request, NMI
 // mask). The NMI mask follows the writes to 70h that the internal RTC
 // accepts; without it the mask output stays 0 as before. Port 61h takes the
 // guest byte writes that no earlier refusal stops.
 wire misc_nmi_mask;
 // The board applies RESETCPU from the request and hold (pcs286_cpu_control).
 wire unused_resetcpu;
 // Byte accesses reach the 8259A pair; word and debug accesses are refused
 // below (a debug read cannot be served without side effects: poll).
 wire pic_access=accept&&!req_word&&!req_debug&&sel_pic;
 // The same for the 8254 (a counter read moves its byte pointer and releases
 // a latched count or status).
 wire pit_access=accept&&!req_word&&!req_debug&&sel_pit;
 // The same for the 8237A pair (address, count and status reads change the
 // flip-flop and the TC bits).
 wire dma_access=accept&&!req_word&&!req_debug&&sel_dma;
 palim_ht101a #(.PIC_OPTIONAL_ICW4(PIC_OPTIONAL_ICW4),.GUEST_SAFE(GUEST_SAFE),.COMPACT(DEVICES_COMPACT)) ht101a(.clk(clk),.reset(reset),.pit_tick(pit_tick),
  .pic_access(pic_access),.pit_access(pit_access),.dma_access(dma_access),
  .writing(req_write),.port(req_port),.wdata(req_wdata[7:0]),
  .pic_idle(pic_idle),.pic_done(pic_done),.pic_rdata(pic_data),.pic_error(pic_error),
  .pit_idle(pit_idle),.pit_done(pit_done),.pit_rdata(pit_data),.pit_error(pit_error),
  .dma_idle(dma_idle),.dma_done(dma_done),.dma_rdata(dma_data),.dma_error(dma_io_error),
  .irq(irqs),.intr(intr),.inta_strobe(inta_strobe),.inta_phase(inta_phase),.inta_ready(inta_ready),.vector(vector),
  .pit_out(pit_out),
  .nmi_mask_write(RTC_ENABLE&&accept&&!req_word&&sel_rtc&&req_write&&req_port==16'h70&&rtc_error==0),.nmi_mask_wdata(req_wdata[7]),.nmi_mask(misc_nmi_mask),
  // The board has no parity DRAM and no I/O channel check line.
  .parity_error(1'b0),.iochck(1'b0),.nmi(chip_nmi),
  // RC is the keyboard controller's reset output; the CPU reports its
  // halt/shutdown status as a level, A1 low for a shutdown.
  .rc(reset_level),.halt_status(cpu_halted||cpu_shutdown),.a1(!cpu_shutdown),
  .cs_dma(cs_dma),.cs_pic(cs_pic),.cs_pit(cs_pit),.cs_8042(cs_8042),.cs_port61(cs_port61),.cs_rtc(cs_rtc),
  .cs_npx_control(cs_npx_control),.cs_npx(unused_cs_npx),
  .resetcpu(unused_resetcpu),.resetcpu_request(cpu_reset_request),.resetcpu_hold(cpu_reset_hold),
  .port61_write(accept&&!req_word&&!req_debug&&req_write&&req_port==16'h61),.port61_wdata(req_wdata[3:0]),.port61_rdata(port61_rdata),
  .refdet(refdet),.refresh_ack(refresh_ack),.pc_speaker(pc_speaker),.refresh_pending(refresh_pending),
  // CPUHRQ and CPUHLDA (GC101 p.5-6): after a service the pair drops HRQ
  // and waits for HLDA to go low (8237A data sheet p.6).
  .dreq(dreq),.dma_pending(dma_pending),.dma_grant(dma_grant),
  .cycle_valid(cycle_valid),.cycle_channel(cycle_channel),.cycle_type(cycle_type),.cycle_wdata(cycle_wdata),
  .cycle_done(cycle_done),.cycle_rdata(cycle_rdata),
  .end_valid(end_valid),.end_channel(end_channel),.end_tc(end_tc),.end_error(end_error),.mem_valid(dma_valid),.mem_ready(dma_ready),.mem_word(dma_word),.mem_write(dma_write),
  .mem_address(dma_address),.mem_wdata(dma_wdata),.mem_rsp_valid(dma_rsp_valid),.mem_rsp_ready(dma_rsp_ready),.mem_rdata(dma_rdata),.mem_error(dma_error),
  .dma1_enabled(dma1_enabled),.dma1_to_memory(dma1_to_memory));
 assign nmi_mask=RTC_ENABLE?misc_nmi_mask:1'b0;
 generate if(RTC_ENABLE)begin:internal_rtc
 pcs286_rtc_ports rtc(.clk(clk),.reset(reset),.tick(rtc_tick),.access(accept&&!req_word&&sel_rtc),.writing(req_write),.debug_access(req_debug),
  .port(req_port),.wdata(req_wdata[7:0]),.rdata(rtc_data),.error(rtc_error),.irq8(rtc_irq),.nmi_mask(misc_nmi_mask));
 // The DS1287 has no calendar error state.
 assign calendar_error=0;
 end else begin
  assign rtc_data=8'hff;assign rtc_error=1;assign rtc_irq=0;assign calendar_error=0;
 end endgenerate
 always @(posedge clk)begin
  if(reset)begin active<=0;legacy_reply<=0;saved_data<=0;saved_error<=0;fdc_wait<=0;pic_wait<=0;pit_wait<=0;dma_wait<=0;sio_wait<=0;end
  else begin
   if(rsp_valid&&rsp_ready)active<=0;
   // The chip answers later: its byte replaces the placeholder below.
   if(fdc_done)begin fdc_wait<=0;saved_data<={8'b0,fdc_data};end
   if(!MODULES&&slow_done)begin fdc_wait<=0;saved_data<={8'b0,slow_data};end
   if(fdc_access||slow_access)fdc_wait<=1;
   if(pic_done)begin pic_wait<=0;saved_data<={8'b0,pic_data};saved_error<=pic_error;end
   if(pic_access)pic_wait<=1;
   if(pit_done)begin pit_wait<=0;saved_data<={8'b0,pit_data};saved_error<=pit_error;end
   if(pit_access)pit_wait<=1;
   if(dma_done)begin dma_wait<=0;saved_data<={8'b0,dma_data};saved_error<=dma_io_error;end
   if(dma_access)dma_wait<=1;
   if(sio_done)begin sio_wait<=0;saved_data<={8'b0,sio_data};end
   if(sio_access)sio_wait<=1;
   if(accept)begin
    active<=1;legacy_reply<=legacy&&MODULES;saved_data<=0;saved_error<=0;
    if(!legacy||!MODULES)begin
     if(req_word||(req_write&&req_debug))saved_error<=2;
     else if(sel_pic)begin if(req_debug)saved_error<=2;end
     else if(sel_pit)begin if(req_debug)saved_error<=2;end
     else if(sel_dma)begin if(req_debug)saved_error<=2;end
     else if(sel_rtc)begin
      // The board has no read path at 70h: in the FF profile that read is
      // an open-bus byte. DEBUG still inspects the index/mask, and all other
      // RTC errors propagate.
      if(IO_HOLES_FF&&!req_write&&!req_debug&&req_port==16'h70)saved_data<=16'h00ff;
      else begin saved_data<={8'b0,rtc_data};saved_error<=rtc_error;end
     end
     else if(sel_lpt||sel_com)begin if(req_debug)saved_error<=2;end
     else if(sel_video_setup)begin saved_data<={8'b0,video_setup_data};saved_error<=video_setup_error;end
     // A debug read cannot be served without side effects (the data port
     // advances, a read of 3F7h can switch the chip's mode): refused.
     else if(sel_fdc)begin if(req_debug)saved_error<=2;end
     else if(sel_fdc_open)begin if(IO_HOLES_FF)saved_data<=16'h00ff;else saved_error<=1;end
     // F0h (clear busy) and F1h (reset) are 8-bit OUT commands for the
     // 80287 (IBM 6280070 p.1-37, p.1-39); no 80287 is fitted, so a write
     // changes nothing and a read finds no driver on the data bus: FFh.
     else if(sel_npx_absent)saved_data<=16'h00ff;
     else if(legacy)saved_data<=0;
     else if(sel_p61)saved_data<={8'b0,port61_rdata};
     // A port no board device decodes: with IO_HOLES_FF no device drives the
     // data bus, so a read returns FFh and a write is lost; otherwise the
     // access is reported as refused (error 1).
     else if(IO_HOLES_FF&&unclaimed_io)saved_data<=16'h00ff;
     else saved_error<=1;
     if(req_write)saved_data<=0;
    end
   end
  end
 end
endmodule
