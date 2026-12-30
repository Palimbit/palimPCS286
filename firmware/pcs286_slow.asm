; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; Program of pcs286_slow_devices: start and main loop, M5L8042-243P keyboard
; controller, IOC02 reset values, keyboard and PS/2 mouse; the floppy
; controller is in pcs286_slow_fdc.asm. The sources and the choices behind
; each behaviour are in the headers of rtl/pcs286_m5l8042_243p.sv,
; rtl/pcs286_set2_keyboard.sv and rtl/pcs286_ps2_mouse.sv; here is only how it
; is done. Assembler: palim slow_asm.py; build: tools/make_slow_firmware.py.
;
; One pass of the main loop does at most one thing for the floppy and one for
; the rest and never waits, so its time is bounded (checked by the build).

; ---- Flags of the hardware (jf, jnf).
.equ IBF 3
.equ OBF 4
.equ F1 5
.equ TIMER 6
.equ KEY 7
.equ MOUSE 8

; ---- Data memory.
.constants 0x000, 0x077
.volatile 0x140, 0x17f
.at 0x78
.var T0
.var T1
.var T2
.var T3
; Keyboard controller. CCB, the command byte, is byte 0 of its RAM (120h).
.equ CCB 0x120
.var LINE        ; keyboard line: 0 idle, 1 byte to send, 2 waits for the answer
.var LINE_TIME   ; 500 us units
.var ALINE       ; auxiliary line, the same
.var ALINE_TIME
.var SENT        ; the byte for the device
.var PARAM       ; command that waits for a data byte
.var F0V         ; system flag, status bit 2
.var BREAK       ; 80h after F0h with translation
.var AUX         ; the byte in DBBOUT came from the auxiliary device
.var PULSE       ; passes left of an output pulse
.var OPORT       ; output port as written
.var LEVELS      ; its bits 1-0 now: A20 and reset
; Keyboard.
.var KN          ; answer bytes left
.var K0
.var K1
.var K2
.var KRESEND
.var KLAST
.var KIDENT      ; the ID is being sent
.var KRESET      ; the acknowledge of FFh is being sent
.var KOPT        ; command that waits for an option
.var KSET
.var KSCAN       ; scanning enabled
.var KBAT        ; power-on delay and test left, 4.17 ms units
.var KDELAY
.var KPERIOD
.var KFILL       ; next key type to set, 0 none
.var KTYPE       ; type to set, FFh the defaults
.var FHEAD       ; buffer: first byte, bytes, overrun
.var FCOUNT
.var FOVER
.var IN_E0
.var IN_F0
.var IN_PAUSE
.var OUT_F0
.var TYPING      ; typematic key
.var TYP_E0
.var TYP_CODE
.var TYP_TIME
; Mouse.
.var MN          ; bytes left to send
.var MP          ; next of them
.var ML          ; bytes of the last answer
.var MB 4
.var MMODE       ; bit 7 wrap, 6 remote, 5 reporting, 4 scaling 2:1
.var MRATE       ; sample period, 500 us units
.var MRATE_VALUE
.var MRES
.var MPARAM
.var MRESET      ; the acknowledge of FFh is being sent
.var MBAT
.var MSAMPLE     ; 500 us units
.var MCHANGED
.var MBUTTONS
.var MOVER       ; bit 6 X, bit 7 Y
.var MXL
.var MXH
.var MYL
.var MYH
.var PRE4
.var PRE33

; Keyboard buffer (100h-10Fh), port cells (110h-11Fh), controller RAM
; (120h-13Fh, by the command byte), bus registers (140h-17Fh).
.equ ACK 0x110
.equ GO 0x111
.equ LINES 0x112
.equ P2 0x113
.equ STEP_PULSE 0x11a   ; a write is a step pulse of drive A
.equ DBBOUT 0x140
.equ STATUS 0x144
.equ DBBIN 0x160
.equ COMMAND 0x164
.equ IOC_CONTROL 0x168
.equ IOC_DATA 0x16a
.equ IN_KEY 0x178
.equ IN_FLAGS 0x179
.equ IN_X 0x17a
.equ IN_Y 0x17b
; ACK bits.
.equ A_IBF 1
.equ A_INPUT 2
.equ A_TIMER 4
; Types: offset of the type of set 3 code 04h-7Eh in page 3. Bits 1-0 the
; default, 3-2 the present type {typematic, break}, bit 4 a key.
.equ TYPES 0x81
.equ PAUSE_TYPE 0xe3
.equ T_BREAK 4
.equ T_TYPEMATIC 8

; Times in 4.17 ms units (125 us x 33), and the length of an output pulse in
; passes of the main loop (over 6 us).
.equ POR 36
.equ BAT 72
.equ PULSE_PASSES 8

; ---------------------------------------------------------------- reset
 ld a,#T1             ; the variables, and the bytes by unit in page 2
 st T0
clear:
 .loop 135
 ld x,T0
 ld a,T0
 cmp #UNITS
 jnc clear_variable
 ld a,#0
 st [2,x]
clear_variable:
 ld a,#0
 st [0,x]
 inc T0
 jnz clear
 ld a,#0x20
 st T0
clear_ram:
 .loop 32
 ld x,T0
 ld a,#0
 st [1,x]
 inc T0
 ld a,T0
 cmp #0x40
 jnz clear_ram
 ld a,#0x10
 st CCB
 ld a,#0xff
 st OPORT
 st P2
 st KTYPE
 ld a,#0xfe
 st KLAST
 ld a,#3
 st LEVELS
 st LINES
 ld a,#0xf0          ; bits 7-4 read 1 until the first byte
 st STATUS
 ld a,#0
 st DBBOUT
 st IOC_CONTROL
 ld a,#0x20          ; the data latch holds 00h: bit 5 reads inverted
 st IOC_DATA
 ld a,#2
 st KSET
 call mouse_defaults
 ld a,#POR+BAT
 st KBAT
 ld a,#TYPES+4
 st KFILL
 call rate_default
 ld a,#4
 st PRE4
 ld a,#33
 st PRE33
 ld a,#0xff
 st 0x152             ; 3F2h is write only
 ld a,#0
 st DOR
 ld a,#2              ; 250 kbit/s
 st CCR
 st RATE
 ld a,#16
 st FMS_UNIT
 st FMS
 ld a,#0xf0
 st STEP_TIME
 ld a,#0x80
 st CHANGED
 jmp fdc_reset        ; opens the bus too

; ------------------------------------------------------------ main loop
main:
 jf FEV,fdc_event
 ld x,FST
 jx fs_reset,fs_idle,fs_command,fs_result,fs_prepare,fs_no_mark,fs_search,fs_locate,fs_fetch,fs_fetched,fs_read_slot,fs_write_slot,fs_write_byte,fs_written,fs_format_slot
fdc_done:             ; the floppy had its turn: the rest
 jf TIMER,timer
 chk PULSE
 jnz pulse
after_pulse:
 jf IBF,host_byte
device_bytes:
 chk LINE
 jnz line_busy
 chk ALINE
 jnz aline_busy
to_controller:
 jf OBF,devices       ; both clocks are low while a byte is in DBBOUT
 jmp keyboard_byte

; ---- The byte of the host. The controller takes none while a line is busy.
host_byte:
 ld a,LINE
 or f,ALINE
 jnz device_bytes
 jf F1,host_command
 ld a,DBBIN
 st T0
 ld a,#A_IBF
 st ACK
 ld a,PARAM
 jz to_keyboard
 cmp #0xa5            ; data up to and including 00h
 jnz h_param
 chk T0
 jnz main
h_param:
 st T1
 ld a,#0
 st PARAM
 ld a,T1
 cmp #0x84
 jz h_p2
 cmp #0xd1
 jz h_output_port
 cmp #0xd2
 jz h_as_keyboard
 cmp #0xd3
 jz h_as_mouse
 cmp #0xd4
 jz to_mouse
 cmp #0xa5
 jz main
 and x,#0x3f          ; 60h-7Fh: controller RAM 20h-3Fh of page 1
 ld a,T0
 st [1,x]
 ld a,T1
 cmp #0x60
 jnz main
 ld a,#4              ; the command byte: bit 2 is the system flag too
 and a,T0
command_byte_changed: ; A: the system flag
 st F0V
 ld a,#0xfb
 and a,STATUS
 or a,F0V
 st STATUS
 jmp interrupts
h_p2:
 ld a,T0
 st P2
 jmp main
h_output_port:
 ld a,T0
 st OPORT
 chk PULSE
 jnz main
levels_from_port:
 ld a,#3
 and a,OPORT
 st LEVELS
interrupts:
 call set_lines
 jmp main
h_as_keyboard:
 ld a,T0
 jmp produce
h_as_mouse:
 ld a,T0
 jmp produce_aux
to_keyboard:
 ld a,#0xef
 and m,CCB
 ld a,T0
 st SENT
 ld a,#1
 st LINE
 ld a,#30             ; 15 ms
 st LINE_TIME
 jmp main
to_mouse:
 ld a,#0xdf
 and m,CCB
 ld a,T0
 st SENT
 ld a,#1
 st ALINE
 ld a,#30
 st ALINE_TIME
 jmp main

host_command:
 ld a,COMMAND
 st T0
 ld a,#A_IBF
 st ACK
 ld a,#0
 st PARAM
 ld a,T0
 cmp #0xf0
 jc c_pulse
 cmp #0x20
 jnc main
 cmp #0x40
 jc c_not_read
 ld x,T0              ; 20h-3Fh: controller RAM
 ld a,[1,x]
 jmp produce
c_not_read:
 cmp #0x60
 jnc main
 cmp #0x80
 jnc c_parameter
 jz c_p2
 cmp #0x84
 jz c_parameter
 cmp #0xa4
 jz c_a4
 cmp #0xa5
 jz c_parameter
 cmp #0xa7
 jz c_a7
 cmp #0xa8
 jz c_a8
 cmp #0xa9
 jz c_zero
 cmp #0xaa
 jz c_self_test
 cmp #0xab
 jz c_zero
 cmp #0xad
 jz c_ad
 cmp #0xae
 jz c_ae
 cmp #0xc0
 jz c_input_port
 cmp #0xd0
 jz c_output_port
 cmp #0xe0
 jz c_test_inputs
 cmp #0xd5            ; D1h-D4h
 jc main
 cmp #0xd1
 jnc main
c_parameter:
 st PARAM
 jmp main
c_p2:
 ld a,P2
 jmp produce
c_a4:
 ld a,#0xf1
 jmp produce
c_a7:
 ld a,#0x20
 or m,CCB
 jmp main
c_a8:
 ld a,#0xdf
 and m,CCB
 jmp main
c_ad:
 ld a,#0x10
 or m,CCB
 jmp main
c_ae:
 ld a,#0xef
 and m,CCB
 jmp main
c_zero:
 ld a,#0
 jmp produce
c_self_test:
 ld a,#0x0c
 or a,CCB
 and a,#0xef
 st CCB
 ld a,#0
 st BREAK
 ld a,#4
 st F0V
 ld a,#0x55
 jmp produce
c_input_port:         ; P1: inhibit switch open, auxiliary data line high
 ld a,#0x82
 jmp produce
; Lines: 7 keyboard data, 6 keyboard clock (low with command byte bit 4),
; 5 IRQ12, 4 IRQ1 (which byte is in DBBOUT), 3 auxiliary clock (low with
; command byte bit 5), 2 auxiliary data, 1 A20, 0 reset.
c_output_port:
 ld a,#0x84
 and a,OPORT
 or a,LEVELS
 st T0
 call keyboard_clock
 jz co_1
 ld a,#0x40
 or m,T0
co_1:
 ld a,#8
 and f,OPORT
 jz co_2
 ld a,#0x20
 and f,CCB
 jnz co_2
 ld a,#8
 or m,T0
co_2:
 jnf OBF,co_4
 ld a,#0x10
 chk AUX
 jz co_3
 ld a,#0x20
co_3:
 or m,T0
co_4:
 ld a,T0
 jmp produce
c_test_inputs:
 ld a,#0
 st T0
 ld a,#0x80
 and f,OPORT
 jz ct_1
 inc T0
 inc T0
ct_1:
 call keyboard_clock
 jz ct_2
 inc T0
ct_2:
 ld a,T0
 jmp produce
keyboard_clock:       ; Z: the clock output is low
 ld a,#0x40
 and f,OPORT
 jz kc_ret
 ld a,#0x10
 and a,CCB
 xor f,#0x10
kc_ret:
 ret
; F0h-FFh: the output port bits whose command bit is 0 go low.
c_pulse:
 cmp #0xff
 jz main
 and a,#3
 and a,OPORT
 st LEVELS
 ld a,#PULSE_PASSES
 st PULSE
 jmp interrupts
pulse:
 dec PULSE
 jnz after_pulse
 jmp levels_from_port

; ---- A byte for the host: A into DBBOUT.
produce_aux:
 st DBBOUT
 ld a,#1
 st AUX
 ld a,#0x30
 jmp produce_status
produce:
 st DBBOUT
 ld a,#0x10           ; status bit 4: the inhibit switch is open
produce_errors:       ; DBBOUT written, A: status bits 7-4
 st T2
 ld a,#0
 st AUX
 ld a,T2
produce_status:
 or a,F0V
 st STATUS
 call set_lines
 ld a,#1
 st GO
 jmp main

; IRQ1 and IRQ12 follow OBF; which of them, if any, and A20 and reset.
set_lines:
 chk AUX
 jnz sl_aux
 ld a,#1
 and a,CCB
 jz sl_out
 ld a,#4
 jmp sl_out
sl_aux:
 ld a,#2
 and a,CCB
 jz sl_out
 ld a,#8
sl_out:
 or a,LEVELS
 st LINES
 ret

; ---- A byte waits for its device.
line_busy:
 ld a,#1
 cmp LINE
 jnz to_controller
 ld a,KBAT
 or f,KFILL
 jnz devices
 ld a,#2
 st LINE
 ld a,#50             ; 25 ms
 st LINE_TIME
 jmp keyboard_command
aline_busy:
 ld a,#1
 cmp ALINE
 jnz to_controller
 ld a,MRESET
 or f,MBAT
 jnz devices
 ld a,#8
 and f,OPORT
 jz devices
 ld a,#0x20
 and f,CCB
 jnz devices
 ld a,#2
 st ALINE
 ld a,#50
 st ALINE_TIME
 jmp mouse_command

; ---- A byte of the keyboard for the controller, OBF clear.
keyboard_byte:
 ld a,#0x40
 and f,OPORT
 jz mouse_byte
 ld a,ALINE
 or f,LINE
 jz kb_idle
 chk ALINE
 jnz mouse_byte
 jmp kb_free          ; the answer to a byte sent
kb_idle:
 jf IBF,devices
 ld a,#0x10
 and f,CCB
 jnz mouse_byte
kb_free:
 ld a,KLAST
 chk KRESEND
 jnz kb_resend
 chk KN
 jnz kb_answer
 chk KSCAN
 jz mouse_byte
 chk KOPT
 jnz mouse_byte
 chk FCOUNT
 jnz kb_scan
 chk FOVER
 jz repeat
 ld a,#0              ; overrun code: 00h, FFh in set 1
 st FOVER
 ld a,#1
 cmp KSET
 jz kb_overrun_1
 ld a,#0
 jmp kb_sent
kb_overrun_1:
 ld a,#0xff
 jmp kb_sent
kb_scan:
 ld x,FHEAD
 inc a,FHEAD
 and a,#15
 st FHEAD
 dec FCOUNT
 ld a,[1,x]
 jmp kb_sent
kb_resend:
 st T0
 ld a,#0
 st KRESEND
 ld a,T0
 jmp kb_sent
kb_answer:
 ld a,K0
 st T0
 ld a,K1
 st K0
 ld a,K2
 st K1
 dec KN
 jnz kb_not_last
 ld a,#0
 st KIDENT
 chk KRESET
 jz kb_not_last
 st KRESET            ; FFh acknowledged: the assurance test starts
 st KSCAN
 ld a,#BAT
 st KBAT
kb_not_last:
 ld a,T0
kb_sent:
 st T0
 cmp #0xfe
 jz kb_receive
 st KLAST
; The controller takes it: an answer or a scan code.
kb_receive:
 ld a,#0
 st LINE
 ld a,#0x40
 and f,CCB
 jz kb_plain
 ld a,T0
 cmp #0xf0
 jnz kb_translate
 ld a,#0x80
 st BREAK
 jmp main
kb_translate:
 call translate
 or a,BREAK
 st T0
kb_plain:
 ld a,#0
 st BREAK
 ld a,T0
 jmp produce

translate:            ; A: set 2 code to system code
 cmp #0x85
 jc tr_ret
 ld x,T0
 ld a,[2,x]
tr_ret:
 ret

; ---- A byte of the mouse for the controller, OBF clear.
mouse_byte:
 chk MN
 jz devices
 ld a,#8
 and f,OPORT
 jz devices
 ld a,#0x20
 and f,CCB
 jnz devices
 chk LINE
 jnz devices
 chk ALINE
 jnz mb_free
 jf IBF,devices
mb_free:
 ld a,#0
 st ALINE
 ld x,MP
 inc MP
 dec MN
 jnz mb_send
 chk MRESET
 jz mb_send
 st MRESET
 ld a,#BAT
 st MBAT
mb_send:
 ld a,[0,x]
 jmp produce_aux

; ---- What the devices do by themselves.
devices:
 jf KEY,key_event
no_key:
 jf MOUSE,mouse_event
 chk KFILL
 jnz fill
; A stream packet: reporting, not remote, not wrap, nothing else to do.
 ld a,MMODE
 and a,#0xe0
 cmp #0x20
 jnz main
 ld a,MN
 or a,MPARAM
 or f,MSAMPLE
 jnz main
 ld a,MXL
 or a,MXH
 or a,MYL
 or a,MYH
 or a,MOVER
 or f,MCHANGED
 jz main
 jmp stream_packet

fill:                 ; one key type
 ld x,KFILL
 ld a,KTYPE
 cmp #0xff
 jnz fi_type
 ld a,#3
 and a,[3,x]
 st T0
 add a,T0
 st T0
 add a,T0
fi_type:
 st T0
 ld a,#0x13
 and a,[3,x]
 or a,T0
 st [3,x]
 inc KFILL            ; 0 after the last
 jmp main

; ------------------------------------------------- keyboard: key events
key_event:
 chk KFILL
 jnz fill
 ld a,#1
 st T2                ; the byte goes to the buffer
 chk KSCAN
 jz ke_drop
 ld a,KOPT
 or f,KIDENT
 jnz no_key           ; held until the option or the ID is over
 chk KRESET
 jnz ke_drop
 ld a,FCOUNT
 cmp #16
 jnz ke_take
 jmp no_key           ; held until the controller takes a byte
ke_drop:
 ld a,#0
 st T2
ke_take:
 ld a,IN_KEY
 st T0
 ld a,#A_INPUT
 st ACK
 chk T2
 jz ke_context
 ld a,KSET
 cmp #3
 jz ke_set3
 cmp #1
 jz ke_set1
 ld a,T0
 call push
 jmp ke_context
ke_set1:              ; F0h only marks the next code
 ld a,T0
 cmp #0xf0
 jnz ke_code1
 ld a,#0x80
 st OUT_F0
 jmp ke_context
ke_code1:
 call translate
 or a,OUT_F0
 call push
 ld a,#0
 st OUT_F0
 jmp ke_context
ke_set3:
 ld a,IN_PAUSE
 jz k3_no_pause
 cmp #1
 jnz ke_context
 ld x,#PAUSE_TYPE     ; the end of Pause
 ld a,#T_BREAK
 and f,[3,x]
 jz ke_context
 ld a,#0xf0
 call push
 ld a,#0x62
 jmp k3_push
k3_no_pause:
 ld a,T0
 cmp #0xe1
 jnz k3_code
 ld a,#0x62
 jmp k3_push
k3_code:
 call set3_code
 jz ke_context
 chk IN_F0
 jz k3_make
 ld a,#T_BREAK
 and f,[3,x]
 jz ke_context
 ld a,#0xf0
 call push
k3_make:
 ld a,T1
k3_push:
 call push
; The typematic key and the prefixes.
ke_context:
 chk IN_PAUSE
 jz kx_no_pause
 dec IN_PAUSE
 jmp main
kx_no_pause:
 ld a,T0
 cmp #0xe1
 jz kx_e1
 cmp #0xe0
 jz kx_e0
 cmp #0xf0
 jz kx_f0
 chk IN_F0
 jnz kx_break
 st TYP_CODE
 ld a,IN_E0
 st TYP_E0
 ld a,KDELAY
 st TYP_TIME
 ld a,#1
 st TYPING
 ld a,KSET
 cmp #3
 jnz kx_clear
 call set3_code
 jz kx_store          ; no key
 ld a,#T_TYPEMATIC
 and a,[3,x]
kx_store:
 st TYPING
 jmp kx_clear
kx_break:
 cmp TYP_CODE
 jnz kx_clear
 ld a,IN_E0
 cmp TYP_E0
 jnz kx_clear
 ld a,#0
 st TYPING
kx_clear:
 ld a,#0
 st IN_E0
 st IN_F0
 jmp main
kx_e1:
 ld a,#7
 st IN_PAUSE
 jmp main
kx_e0:
 ld a,#0x80
 st IN_E0
 jmp main
kx_f0:
 ld a,#0x80
 st IN_F0
 jmp main

; Set 3 code of the key {IN_E0, T0}: A and T1, Z no key; X: its type (page 3).
set3_code:
 ld a,T0
 chk IN_E0
 jz s3_plain
 cmp #0x80
 jc s3_none
 or x,#0x80
 ld a,[1,x]
 jmp s3_type
s3_plain:
 cmp #0x85
 jc s3_none
 ld x,T0
 ld a,[3,x]
s3_type:
 st T1
 cmp #0x84            ; 84h has the place of 04h
 jnz s3_index
 ld a,#4
s3_index:
 add x,#TYPES
 ld a,T1
 ret
s3_none:
 ld a,#0
 ret

push:                 ; A to the buffer; keeps T0-T2
 st T3
 chk FOVER
 jnz pu_ret
 ld a,FCOUNT
 cmp #16
 jnz pu_store
 ld a,#1
 st FOVER
pu_ret:
 ret
pu_store:
 add a,FHEAD
 and x,#15
 inc FCOUNT
 ld a,T3
 st [1,x]
 ret

; The typematic key repeats. The buffer is empty and the line free.
repeat:
 chk TYPING
 jz mouse_byte
 chk TYP_TIME
 jnz mouse_byte
 jf KEY,mouse_byte
 chk KFILL
 jnz mouse_byte
 ld a,IN_E0
 or a,IN_F0
 or f,IN_PAUSE
 jnz mouse_byte
 ld a,KPERIOD
 st TYP_TIME
 ld a,TYP_CODE
 st T0
 ld a,KSET
 cmp #3
 jz re_set3
 chk TYP_E0
 jz re_code
 ld a,#0xe0
 call push
re_code:
 ld a,#1
 cmp KSET
 jnz re_plain
 ld a,T0
 call translate
 jmp re_push
re_plain:
 ld a,T0
re_push:
 call push
 jmp main
re_set3:
 ld a,TYP_E0
 st IN_E0
 call set3_code
 call push
 ld a,#0
 st IN_E0
 jmp main

; ------------------------------------------------- keyboard: commands
keyboard_command:     ; SENT
 ld a,SENT
 cmp #0xfe
 jnz kc_new
 ld a,#1
 st KRESEND
 jmp main
kc_new:
 ld a,#0
 st KRESEND
 st KRESET
 ld a,#0xfa
 st K0
 ld a,#1
 st KN
 ld a,SENT
 cmp #0xed
 jc kc_command
 ld a,KOPT
 jnz kc_option
kc_wrong:
 ld a,#0xfe
kc_first:
 st K0
 jmp main
kc_option:
 cmp #0xed
 jz kc_leds
 cmp #0xf3
 jz kc_rate
 cmp #0xf0
 jz kc_set
; FBh-FDh: a key by its set 3 code.
 ld a,SENT
 cmp #4
 jz main
 cmp #0x84
 jnz kc_key
 ld a,#4
 jmp kc_key_type
kc_key:
 cmp #0x80
 jc main
kc_key_type:
 add x,#TYPES
 ld a,#0x10
 and f,[3,x]
 jz main              ; no key
 ld a,KOPT
 cmp #0xfb
 jz kc_typematic
 cmp #0xfc
 jz kc_break
 ld a,#0
 jmp kc_write_type
kc_typematic:
 ld a,#T_TYPEMATIC
 jmp kc_write_type
kc_break:
 ld a,#T_BREAK
kc_write_type:
 st T0
 ld a,#0x13
 and a,[3,x]
 or a,T0
 st [3,x]
 jmp main
kc_leds:
 ld a,#0xf8
 and f,SENT
 jnz kc_wrong
kc_option_done:
 ld a,#0
 st KOPT
 jmp main
kc_rate:
 ld a,#0x80
 and f,SENT
 jnz kc_wrong
 ld a,SENT
 call set_rate
 jmp kc_option_done
kc_set:
 ld a,SENT
 jz kc_set_report
 cmp #4
 jc kc_wrong
 st KSET
 jmp kc_option_done
kc_set_report:
 ld a,KSET
 st K1
 ld a,#2
 st KN
 jmp kc_option_done
kc_command:
 ld a,#0
 st KOPT
 st KIDENT
 ld a,SENT
 cmp #0xed
 jz kc_wait_option
 cmp #0xf3
 jz kc_wait_option
 cmp #0xee
 jz kc_first          ; echo
 cmp #0xf0
 jz kc_select
 cmp #0xf2
 jz kc_identify
 cmp #0xff
 jz kc_reset
 cmp #0xf4
 jnc kc_wrong
 jz kc_enable
 cmp #0xf5
 jz kc_disable
 cmp #0xf6
 jz kc_default
 cmp #0xfb
 jnc kc_all_keys
 st KOPT              ; FBh-FDh
 jmp clear_buffer
kc_wait_option:
 st KOPT
 jmp main
kc_select:
 st KOPT
 ld a,#0
 st TYPING
 st OUT_F0
 jmp clear_buffer
kc_identify:
 ld a,#0xab
 st K1
 ld a,#0x83
 st K2
 ld a,#3
 st KN
 st KIDENT
 jmp main
kc_reset:
 st KRESET
 jmp main
kc_enable:
 st KSCAN
 jmp clear_buffer
kc_disable:
 ld a,#0
kc_default:
 st KSCAN
 ld a,#0
 st TYPING
 call rate_default
 ld a,#0xff
 jmp kc_fill
kc_all_keys:          ; F7h typematic, F8h make/break, F9h make, FAh all
 cmp #0xf7
 jz kc_all_typematic
 cmp #0xf8
 jz kc_all_break
 cmp #0xf9
 jz kc_all_make
 ld a,#T_TYPEMATIC+T_BREAK
 jmp kc_fill
kc_all_make:
 ld a,#0
 jmp kc_fill
kc_all_typematic:
 ld a,#T_TYPEMATIC
 jmp kc_fill
kc_all_break:
 ld a,#T_BREAK
kc_fill:
 st KTYPE
 ld a,#TYPES+4
 st KFILL
clear_buffer:
 ld a,#0
 st FHEAD
 st FCOUNT
 st FOVER
 jmp main

; Typematic rate A: delay (1 + bits 6-5) x 250 ms, period (8 + bits 2-0) x
; 2^(bits 4-3), in units of 4.17 ms.
rate_default:
 ld a,#0x2b
set_rate:
 st T0
 ld a,#60
 st KDELAY
 ld a,#0x20
 and f,T0
 jz sr_40
 ld a,#60
 add m,KDELAY
sr_40:
 ld a,#0x40
 and f,T0
 jz sr_period
 ld a,#120
 add m,KDELAY
sr_period:
 ld a,#7
 and a,T0
 or a,#8
 st KPERIOD
 ld a,#0x08
 and f,T0
 jz sr_10
 ld a,KPERIOD
 add m,KPERIOD
sr_10:
 ld a,#0x10
 and f,T0
 jz sr_ret
 ld a,KPERIOD
 add m,KPERIOD
 ld a,KPERIOD
 add m,KPERIOD
sr_ret:
 ret

; ------------------------------------------------------------ mouse
mouse_event:          ; {0, 0, Y8, X8, 0, middle, right, left}, X, Y
 ld a,#7
 and a,IN_FLAGS
 cmp MBUTTONS
 jz me_x
 st MBUTTONS
 ld a,#1
 st MCHANGED
me_x:
 ld a,IN_X
 add m,MXL
 jnc me_x_high
 inc MXH
me_x_high:
 ld a,#0x10
 and f,IN_FLAGS
 jz me_x_check
 dec MXH
me_x_check:           ; -256 to 255
 ld a,MXH
 cmp #1
 jz me_x_over
 cmp #0xfe
 jnz me_y
 ld a,#0xff
 st MXH
 ld a,#0
 jmp me_x_limit
me_x_over:
 ld a,#0
 st MXH
 ld a,#0xff
me_x_limit:
 st MXL
 ld a,#0x40
 or m,MOVER
me_y:
 ld a,IN_Y
 add m,MYL
 jnc me_y_high
 inc MYH
me_y_high:
 ld a,#0x20
 and f,IN_FLAGS
 jz me_y_check
 dec MYH
me_y_check:
 ld a,MYH
 cmp #1
 jz me_y_over
 cmp #0xfe
 jnz me_done
 ld a,#0xff
 st MYH
 ld a,#0
 jmp me_y_limit
me_y_over:
 ld a,#0
 st MYH
 ld a,#0xff
me_y_limit:
 st MYL
 ld a,#0x80
 or m,MOVER
me_done:
 ld a,#A_INPUT
 st ACK
 jmp main

; A stream packet, scaled 2:1 if asked: 0,1,2,3,4,5 -> 0,1,1,3,6,9, from 6
; twice the value.
stream_packet:
 ld a,MRATE
 st MSAMPLE
 ld a,#0x10
 and f,MMODE
 jz sp_send
 ld a,MXL
 st T0
 ld a,MXH
 st T1
 call scale
 ld a,T0
 st MXL
 ld a,MYL
 st T0
 ld a,MYH
 st T1
 call scale
 ld a,T0
 st MYL
sp_send:
 call packet
 ld a,MB+1
 st MB
 ld a,MB+2
 st MB+1
 ld a,MB+3
 st MB+2
 ld a,#3
mouse_clear:          ; A: bytes to send; the counters start again
 st MN
 st ML
 ld a,#MB
 st MP
clear_counters:
 ld a,#0
 st MXL
 st MXH
 st MYL
 st MYH
 st MOVER
 st MCHANGED
 jmp main

; {T1, T0} x 2:1, magnitude in T0, the sign stays in T1.
scale:
 ld a,T0
 chk T1
 jz sc_magnitude
 neg a,T0
 jz sc_minimum        ; -256
sc_magnitude:
 cmp #6
 jc sc_double
 add x,#SCALE
 ld a,[2,x]
 jmp sc_sign
sc_double:
 st T0
 add a,T0
 jnc sc_sign
 chk T1
 jnz sc_minimum
 ld a,#0xff
sc_sign:
 st T0
 chk T1
 jz sc_ret
 neg a,T0
 st T0
sc_ret:
 ret
sc_minimum:
 ld a,#0
 st T0
 ret

packet:               ; the packet of the counters in MB+1 to MB+3
 ld a,MXL
 st MB+2
 ld a,MYL
 st MB+3
 ld a,#0x10
 and a,MXH
 st T0
 ld a,#0x20
 and a,MYH
 or a,T0
 or a,MOVER
 or a,MBUTTONS
 or a,#8
 st MB+1
 ret

mouse_command:        ; SENT
 ld a,#0x80
 and f,MMODE
 jz mc_no_wrap
 ld a,SENT
 cmp #0xff
 jz mc_reset
 cmp #0xec
 jnz mc_answer
 ld a,#0x7f
 and m,MMODE
 jmp mc_ack
mc_no_wrap:
 ld a,MPARAM
 jz mc_command
 cmp #0xe8
 jz mc_resolution
 ld a,SENT            ; the rate
 cmp #10
 jz mc_10
 cmp #20
 jz mc_20
 cmp #40
 jz mc_40
 cmp #60
 jz mc_60
 cmp #80
 jz mc_80
 cmp #100
 jz mc_100
 cmp #200
 jnz mc_wrong
 ld a,#10             ; samples in 500 us units
mc_rate:
 st MRATE
 ld a,SENT
 st MRATE_VALUE
mc_parameter_done:
 ld a,#0
 st MPARAM
mc_ack:
 ld a,#0xfa
mc_answer:            ; one byte
 st MB
 ld a,#1
 jmp mouse_clear
mc_wrong:
 ld a,#0xfe
 jmp mc_answer
mc_10:
 ld a,#200
 jmp mc_rate
mc_20:
 ld a,#100
 jmp mc_rate
mc_40:
 ld a,#50
 jmp mc_rate
mc_60:
 ld a,#33
 jmp mc_rate
mc_80:
 ld a,#25
 jmp mc_rate
mc_100:
 ld a,#20
 jmp mc_rate
mc_resolution:
 ld a,SENT
 cmp #4
 jc mc_wrong
 st MRES
 jmp mc_parameter_done
mc_resend:
 ld a,ML
 st MN
 ld a,#MB
 st MP
 jmp main
mc_command:
 ld a,SENT
 cmp #0xfe
 jz mc_resend
 cmp #0xf4
 jz mc_enable
 cmp #0xf5
 jz mc_disable
 cmp #0xf3
 jz mc_wait
 cmp #0xe8
 jz mc_wait
 cmp #0xe9
 jz mc_status
 cmp #0xeb
 jz mc_read
 cmp #0xf2
 jz mc_identify
 cmp #0xff
 jz mc_reset
 cmp #0xf6
 jz mc_defaults
 cmp #0xe6
 jz mc_scaling_1
 cmp #0xe7
 jz mc_scaling_2
 cmp #0xea
 jz mc_stream
 cmp #0xf0
 jz mc_remote
 cmp #0xee
 jz mc_wrap
 cmp #0xec
 jz mc_ack
 jmp mc_wrong
mc_enable:
 ld a,#0x20
mc_set:
 or m,MMODE
 jmp mc_ack
mc_scaling_2:
 ld a,#0x10
 jmp mc_set
mc_remote:
 ld a,#0x40
 jmp mc_set
mc_wrap:
 ld a,#0x80
 jmp mc_set
mc_disable:
 ld a,#0xdf
mc_mask:
 and m,MMODE
 jmp mc_ack
mc_scaling_1:
 ld a,#0xef
 jmp mc_mask
mc_stream:
 ld a,#0xbf
 jmp mc_mask
mc_wait:
 st MPARAM
 jmp mc_ack
mc_identify:
 ld a,#0
 st MB+1
mc_two:
 ld a,#0xfa
 st MB
 ld a,#2
 jmp mouse_clear
mc_status:            ; {0, remote, reporting, 2:1, 0, left, middle, right}
 ld a,MMODE
 st MB+1
 ld a,#BUTTONS
 add x,MBUTTONS
 ld a,[2,x]
 or m,MB+1
 ld a,MRES
 st MB+2
 ld a,MRATE_VALUE
 st MB+3
 jmp mc_four
mc_read:              ; one packet, not scaled
 call packet
mc_four:
 ld a,#0xfa
 st MB
 ld a,#4
 jmp mouse_clear
mc_reset:
 ld a,#1
 st MRESET
mc_defaults:
 call mouse_defaults
 jmp mc_ack
mouse_defaults:
 ld a,#0
 st MMODE
 st MPARAM
 ld a,#2
 st MRES
 ld a,#20
 st MRATE
 ld a,#100
 st MRATE_VALUE
 ret

; ------------------------------------------------------------ time
timer:                ; every 125 us
 ld a,#A_TIMER
 st ACK
 jmp fdc_time
fdc_time_done:
 dec PRE33
 dec PRE4
 jz ti_500
 ld a,PRE33           ; 0, or below if that was a 500 us tick
 jz ti_4ms
 and a,#0x80
 jz main
ti_4ms:
 ld a,#33             ; 4.125 ms
 add m,PRE33
 chk TYP_TIME
 jz ti_keyboard
 dec TYP_TIME
ti_keyboard:
 chk KBAT
 jz ti_mouse
 dec KBAT
 jnz ti_mouse
 ld a,#0xaa           ; the test has passed
 st K0
 ld a,#1
 st KN
 st KSCAN
 ld a,#2
 st KSET
 call rate_default
 ld a,#0
 st TYPING
 st OUT_F0
 ld a,#0xff
 st KTYPE
 ld a,#TYPES+4
 st KFILL
ti_mouse:
 chk MBAT
 jz main
 dec MBAT
 jnz main
 ld a,#0xaa
 st MB
 ld a,#0
 st MB+1
 ld a,#2
 st MN
 st ML
 ld a,#MB
 st MP
 jmp main
ti_500:
 ld a,#4
 st PRE4
 chk MSAMPLE
 jz ti_line
 dec MSAMPLE
ti_line:
 chk LINE
 jz ti_aline
 dec LINE_TIME
 jnz main
 ld a,#0xfe           ; not taken, or not answered, in time
 st DBBOUT
 ld a,LINE
 st T0
 ld a,#0
 st LINE
 ld a,#0x30           ; transmit time-out
 dec f,T0
 jz produce_errors
 ld a,#0x70           ; and receive time-out
 jmp produce_errors
ti_aline:
 chk ALINE
 jz main
 dec ALINE_TIME
 jnz main
 ld a,#0
 st ALINE
 ld a,#0xfe
 st DBBOUT
 ld a,#1
 st AUX
 ld a,#0x70
 jmp produce_status

.equ SCALE 0x90
.data 0x290, 0, 1, 1, 3, 6, 9
; {middle, right, left} as the status has them.
.equ BUTTONS 0x98
.data 0x298, 0, 4, 1, 5, 2, 6, 3, 7
