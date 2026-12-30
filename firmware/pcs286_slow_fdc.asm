; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; Program of pcs286_slow_devices: WD37C65 floppy controller with drive A, a
; 1.44 MB drive on the image service. The data sheet pages behind each
; behaviour are in vendor/palimPCPeripherals/rtl/chips/palim_wd37c65.sv.
; Byte times, DRQ, its time limit and T/C are in the hardware.

.equ FEV 9           ; an access to look at
.equ SLOT 10         ; the byte prepared is not over
.equ MBUSY 11        ; image request
.equ OVERRUN 12
.equ TC 13
.equ CHOICE 15       ; one of these, by X
.equ X_BAD 0
.equ X_PRESENT 1
.equ X_720 2
.equ X_WRITABLE 3
.equ X_WRITE 4
.equ X_A0 5
.equ X_A1 6
.equ X_ABSENT 7
.equ A_EVENT 8
.equ A_ABORT 0x10
.equ A_ABSENT 0x20
.equ G_RQM 2
.equ G_ARM 4
.equ G_READ 8
.equ G_WRITE 0x28
.equ FDC_LINES 0x114
.equ RATE 0x115
.equ OFFSET 0x116    ; image address: OFFSET, SECTOR (2 x sector + bit 8), SECTOR_H
.equ SECTOR 0x117
.equ SECTOR_H 0x118
.equ MEDIA_BYTE 0x119
.equ MSR 0x154
.equ DATA_OUT 0x155
.equ DIR 0x157
.equ DOR 0x172
.equ DATA_IN 0x175
.equ CCR 0x177

.equ DISK_BYTE 0x15d ; from the image
.var FST             ; state: low byte of an address in the page of states
.var STM             ; main status without the drive busy bits, 0 in a reset
.var RQ              ; G_RQM while the host may use the data register
.var EVENT           ; A_EVENT while an access waits
.var MODE            ; 0 after RST, 1 Base, 2 Special, 3 PC AT
.var GATE            ; 2: IRQ and DMA driven
.var ND              ; 4: non-DMA mode
.var STEP_TIME       ; step rate: 16 x (ms - 1)
.var OPCODE
.var CLASS
.var PN              ; parameter bytes: the next, left
.var PLEFT
.var P0 8
.var RI              ; result bytes: the next, left
.var RLEFT
.var RESULT_INT      ; the result phase asks for service
.var SIS             ; result of SENSE INTERRUPT STATUS
.var UNIT            ; unit of the last command
.var BUSY            ; units with a seek not yet reported
.var STEPPING        ; units that step
.var ATT             ; units with a seek end to report
.var RCHG            ; units with a Ready line change to report
.var RINT            ; its interrupt
.var POLL            ; ticks to the first poll after a reset, 0 done
.var SU              ; units left to look at in this step time unit
.var UB              ; bit of the unit
.var FMS             ; ticks to the next step time unit
.var FMS_UNIT        ; 8 at 500 kbit/s, 14 at 300, 16
.var HEAD            ; cylinder of drive A
.var CHANGED         ; 80h: DSKCHG
.var MEDIUM          ; medium seen: bit 0 present, 1 720 KB
.var SIDE            ; head of the command: 0, 1
.var HU              ; head and unit, for ST0
.var ST1
.var ST2
.var EC              ; ID register
.var EH
.var ER
.var EN
.var WL              ; ticks left, for a search or the image
.var WH
.var LAST
; Bytes among the bus registers that no port reaches.
.equ R0 0x145        ; result, 7 bytes
.equ PS 0x14c        ; READ A TRACK: physical sector, sectors read
.equ COUNT 0x14d
.equ S_NE 0x14e      ; SCAN: a byte differed, the disk's was above, below
.equ S_GT 0x14f
.equ S_LT 0x158
.equ BL 0x159
.equ BH 0x15a
.equ FIDX 0x15b
.equ DRAIN 0x15c     ; T/C: the rest of the sector without the host
.equ EOT P0+5
.equ STP P0+7

; By unit, in page 2.
.equ U_TIME 0xe4     ; to the next step, as STEP_TIME
.equ U_ATT 0xe8      ; ST0 of a seek end
.equ PCN 0xec
.equ NCN 0xf0
.equ U_HEAD 0xf4     ; head and unit
.equ U_MODE 0xf8     ; bit 0 RECALIBRATE, bit 1 the unit is not drive A
.equ STEPS 0xfc
.equ UNITS 0xe4

; Commands by bits 4-0: class, and the bits 7-5 that must be 0.
.equ C_READ 1
.equ C_READ_DELETED 2
.equ C_WRITE 3
.equ C_WRITE_DELETED 4
.equ C_READ_TRACK 5
.equ C_READ_ID 6
.equ C_FORMAT 7
.equ C_SCAN_EQUAL 8
.equ C_SCAN_LOW 9
.equ C_SCAN_HIGH 10
.equ C_RECALIBRATE 11
.equ C_SENSE_INTERRUPT 12
.equ C_SPECIFY 13
.equ C_SENSE_DRIVE 14
.equ C_SEEK 15
.equ COMMANDS 0xa0
.data 0x2a0, 0, 0, 0x85, 0xed, 0xee, 0x23, 0x01, 0xeb, 0xec, 0x24, 0xa6, 0, 0x02, 0xa7, 0, 0xef
.data 0x2b0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 10, 0, 0
; Parameter bytes by class.
.equ PARAMETERS 0xc0
.data 0x2c0, 0, 8, 8, 8, 8, 8, 1, 5, 8, 8, 8, 1, 0, 2, 1, 2
.equ BITS 0xd0
.data 0x2d0, 1, 2, 4, 8
; Lowest unit of a mask.
.equ LOWEST 0xd4
.data 0x2d4, 0, 0, 1, 0, 2, 0, 1, 0, 3, 0, 1, 0, 2, 0, 1, 0

; ------------------------------------------------------- host accesses
fdc_event:
 ld a,#A_EVENT
 st EVENT
 ld x,#X_A0
 jnf CHOICE,fe_even
 ld x,#X_A1
 jf CHOICE,fe_control
; 3F5h
 ld x,#X_WRITE
 jnf CHOICE,fe_read
 chk MODE
 jz fe_base
 ld a,FST
 cmp #<fs_idle
 jz fc_new
 cmp #<fs_command
 jz fc_parameter
 jmp fdc_update
fe_read:
 chk MODE
 jz fe_base
 ld a,FST
 cmp #<fs_result
 jnz fdc_update
 ld a,#0              ; the first byte read ends the interrupt
 st RESULT_INT
 inc RI
 dec RLEFT
 jz fdc_idle          ; the last one
 ld x,RI
 ld a,[1,x]
 st DATA_OUT
 jmp fdc_update
fe_even:
 ld x,#X_A1
 jf CHOICE,fe_operations
fe_check_held:        ; 3F4h, and any port after RST: Base mode
 chk MODE
 jnz fdc_update
fe_base:
 ld a,#1
 st MODE
 ld a,#2
 st GATE
fdc_start:            ; the reset is over: the poll comes 1.024 ms later
 ld a,#1
 add a,FMS_UNIT
 st POLL
fdc_idle:
 ld a,#<fs_idle
 st FST
 ld a,#0x80
 st STM
 ld a,#G_RQM
 st RQ
 ld a,#0
 st RESULT_INT
 st SIS
 ld a,#0xff
 st DATA_OUT
 jmp fdc_update
fe_control:           ; 3F7h
 ld x,#X_WRITE
 jnf CHOICE,fe_read_change
 ld a,CCR
 st RATE
 ld a,#3
 and a,CCR
 st T0
 ld a,#8
 chk T0
 jz fe_unit
 ld a,#14
 dec f,T0
 jz fe_unit
 ld a,#16
fe_unit:
 st FMS_UNIT
 jmp fe_check_held
fe_read_change:       ; in a soft reset with the motors off: Special mode
 ld a,MODE
 cmp #2
 jnc fe_check_held
 ld a,DOR
 and f,#0x34
 jnz fdc_update
 and f,#0x80
 jz fe_at
 ld a,#2
 st MODE
 jmp fdc_update
fe_at:
 ld a,#3
 st MODE
 jmp fdc_update
fe_operations:        ; 3F2h
 ld x,#X_WRITE
 jnf CHOICE,fdc_update
 ld a,MODE
 cmp #2
 jz fo_mode
 ld a,#3
 st MODE
fo_mode:
 ld a,#8
 and a,DOR
 jz fo_gate
 ld a,#2
fo_gate:
 st GATE
 ld a,#4
 and f,DOR
 jz fdc_reset
 ld a,FST
 cmp #<fs_reset
 jz fdc_start
 jmp fdc_update
fdc_reset:
 ld a,#A_ABORT
 st ACK
 ld a,#<fs_reset
 st FST
 ld a,#0
 st STM
 st RQ
 st RESULT_INT
 st SIS
 st BUSY
 st STEPPING
 st ATT
 st RCHG
 st RINT
 st POLL
 ld a,#0xff
 st DATA_OUT
; What the host sees, and the access that waited is over.
fdc_update:
 ld a,RQ
 jmp up_show
fdc_update_quiet:     ; no access is over: RQM stays
 ld a,#0
up_show:
 st T3
 ld a,STM
 or a,BUSY
 st MSR
 call drive_a_selected
 jz up_selected
 ld a,#0x7f
 jmp up_change
up_selected:
 ld a,CHANGED
 or a,#0x7f
up_change:
 st DIR
 ld a,T3              ; RQM before the interrupt
 st GO
 ld a,RESULT_INT
 jnz up_lines
 chk SIS
 jnz up_lines
 ld a,ATT
 or a,RINT
 jz up_lines
 ld a,#1
up_lines:             ; the first time, this write opens the bus
 or a,GATE
 or a,ND
 st FDC_LINES
 ld a,EVENT
 st ACK
 ld a,#0
 st EVENT
 jmp fdc_done

; Z: drive A is selected, by the operations register in PC AT mode, else by
; the unit of the last command.
drive_a_selected:
 ld a,MODE
 jz ds_no
 cmp #3
 jz ds_at
 chk UNIT
 jnz ds_no
 ret
ds_at:
 ld a,#0x13
 and a,DOR
 xor f,#0x10
 jnz ds_no
 ret
ds_no:
 ld a,#1              ; not Z
 ret

; ------------------------------------------------------- commands
fc_new:
 ld a,DATA_IN
 st OPCODE
 and a,#0x1f
 add x,#COMMANDS
 ld a,[2,x]
 st CLASS
 cmp #0xe0+C_SENSE_INTERRUPT
 jnz fc_no_sis
 and a,OPCODE
 cmp #8
 jz sense_interrupt
fc_no_sis:
; The Ready line changes not read are kept only until another command.
 ld a,POLL
 or f,RINT
 jnz fc_keep
 st RCHG              ; A is 0
fc_keep:
 ld a,#0xe0
 and a,CLASS
 and f,OPCODE
 jnz fc_invalid
 ld a,#0x0f
 and m,CLASS
 jz fc_invalid
 chk ATT              ; a seek end has to be read first
 jnz fc_invalid
 ld a,CLASS
 cmp #C_SEEK
 jz fc_accept
 cmp #C_RECALIBRATE
 jz fc_accept
 chk STEPPING
 jnz fc_invalid
fc_accept:
 add x,#PARAMETERS
 ld a,[2,x]
 st PLEFT
 ld a,#P0
 st PN
 ld a,#<fs_command
 st FST
 ld a,#0x90
 st STM
 jmp fdc_update
fc_invalid:
 ld a,#0x80
one_result:
 st R0
 ld a,#1
results:              ; A: bytes; no interrupt
 st RLEFT
 ld a,#<fs_result
 st FST
 ld a,#0xd0
 st STM
 ld a,#G_RQM
 st RQ
 ld a,#R0
 st RI
 ld a,R0
 st DATA_OUT
 jmp fdc_update

fc_parameter:
 ld x,PN
 ld a,DATA_IN
 st [0,x]
 inc PN
 dec PLEFT
 jnz fdc_update
 ld a,CLASS
 cmp #C_SPECIFY
 jz specify
 ld a,#3
 and a,P0
 st UNIT
 ld a,#7
 and a,P0
 st HU
 ld a,CLASS
 cmp #C_SENSE_DRIVE
 jz sense_drive
 cmp #C_SEEK
 jz seek
 cmp #C_RECALIBRATE
 jz seek
 jmp execute
specify:
 not a,P0
 and a,#0xf0
 st STEP_TIME
 ld a,#1
 and a,P0+1
 st T0
 add a,T0
 st T0
 add a,T0
 st ND
 jmp fdc_idle
sense_drive:          ; ST3
 ld a,#0x20
 or a,HU
 st R0
 call drive_a_selected
 jnz sd_result
 ld x,#X_WRITABLE
 jf CHOICE,sd_head
 ld a,#0x48
 or m,R0
sd_head:
 chk HEAD
 jnz sd_result
 ld a,#0x10
 or m,R0
sd_result:
 ld a,R0
 jmp one_result

; ST0 and PCN of a unit with an interrupt cause: a seek end before a Ready
; line change, the lowest unit first.
sense_interrupt:
 ld a,#0
 st RINT
 ld a,ATT
 jz si_ready
 call lowest
 ld a,#U_ATT
 add x,T0
 ld a,[2,x]
 st R0
 ld a,UB
 xor m,ATT
 ld a,UB
 xor m,BUSY
 jmp si_two
si_ready:
 ld a,RCHG
 jz fc_invalid
 call lowest
 ld a,#0xc0
 or a,T0
 st R0
 ld a,UB
 xor m,RCHG
si_two:
 ld a,#PCN
 add x,T0
 ld a,[2,x]
 st R0+1
 ld a,#1
 st SIS
 ld a,#2
 jmp results
lowest:               ; of the units in A: T0, its bit UB
 add x,#LOWEST
 ld a,[2,x]
 st T0
 add x,#BITS
 ld a,[2,x]
 st UB
 ret

; SEEK, RECALIBRATE: the first step at once.
seek:
 call drive_a_selected
 jz se_a
 ld a,#2
 jmp se_mode
se_a:
 ld a,#0
se_mode:
 st T1
 ld a,CLASS
 cmp #C_SEEK
 jz se_store
 inc T1
se_store:
 ld a,UNIT
 st SU
 add x,#U_MODE
 ld a,T1
 st [2,x]
 ld a,UNIT
 add x,#U_HEAD
 ld a,HU
 st [2,x]
 ld a,UNIT
 add x,#STEPS
 ld a,#0
 st [2,x]
 call unit_bit
 or m,BUSY
 ld a,UB
 or m,STEPPING
 ld a,CLASS
 cmp #C_SEEK
 jz se_target
 ld a,#PCN
 add x,SU
 ld a,#0
 st [2,x]
 jmp se_idle
se_target:
 ld a,#NCN
 add x,SU
 ld a,P0+1
 st [2,x]
se_idle:
 ld a,#U_TIME
 add x,SU
 ld a,#0
 st [2,x]
 inc SU               ; looked at in the next pass
 jmp fdc_idle
unit_bit:             ; A and UB: bit of the unit SU
 ld a,SU
 add x,#BITS
 ld a,[2,x]
 st UB
 ret

; ------------------------------------------------- between commands
fdc_background:
; The drive's DSKCHG latch: a disk put in, taken out or of the other size.
 ld x,#X_ABSENT        ; out since the last look, perhaps in again
 jnf CHOICE,bg_now
 ld a,#A_ABSENT
 st ACK
 ld a,#0
 jmp ft_seen
bg_now:
 ld a,#0
 ld x,#X_PRESENT
 jnf CHOICE,ft_seen
 ld a,#1
 ld x,#X_720
 jnf CHOICE,ft_seen
 ld a,#3
ft_seen:
 cmp MEDIUM
 jz bg_medium_same
 st MEDIUM
 ld a,#0x80
 st CHANGED
 jmp fdc_update_quiet
bg_medium_same:
 chk SU
 jnz unit_time
 dec f,POLL           ; 1: time for the poll
 jnz fdc_done
 ld a,FST
 cmp #<fs_idle
 jnz fdc_done
 ld a,#0
 st POLL
 ld a,#0x0f
 st RCHG
 ld a,#1
 st RINT
 jmp fdc_update_quiet
; One unit, every step time unit.
unit_time:
 dec SU
 call unit_bit
 and f,STEPPING
 jz fdc_done
 ld a,#U_TIME
 add x,SU
 ld a,#0xf0
 add m,[2,x]
 jc fdc_done
 ld a,STEP_TIME
 st [2,x]
 ld a,#U_MODE
 add x,SU
 ld a,[2,x]
 st T1                ; bit 0 RECALIBRATE, bit 1 not drive A
 ld a,#1
 and f,T1
 jz unit_seek
 dec a,T1             ; done with TRACK 00, or after 77 pulses
 or f,HEAD
 jz seek_end
 ld a,#STEPS
 add x,SU
 inc [2,x]
 ld a,[2,x]
 st T2
 call step_out
 dec a,T1
 or f,HEAD
 jz seek_end
 ld a,T2
 cmp #77
 jnz fdc_done
 ld a,#0x70
 jmp seek_end_code
unit_seek:
 call at_target
 jz seek_end
 jc us_out
 ld a,#PCN
 add x,SU
 inc [2,x]
 call step_in
 jmp us_check
us_out:
 ld a,#PCN
 add x,SU
 dec [2,x]
 call step_out
us_check:
 call at_target
 jnz fdc_done
seek_end:
 ld a,#0x20
seek_end_code:
 st T2
 ld a,#U_HEAD
 add x,SU
 ld a,[2,x]
 or m,T2
 ld a,#U_ATT
 add x,SU
 ld a,T2
 st [2,x]
 ld a,UB
 or m,ATT
 ld a,UB
 xor m,STEPPING
 jmp fdc_update_quiet
at_target:            ; Z: there; C: PCN above NCN
 ld a,#NCN
 add x,SU
 ld a,[2,x]
 st T0
 ld a,#PCN
 add x,SU
 ld a,[2,x]
 cmp T0
 ret
; A step pulse. The head stops at track 0 and at cylinder 79.
step_out:
 ld a,#2
 and f,T1
 jnz st_ret
 chk HEAD
 jz st_pulse
 dec HEAD
st_pulse:             ; it clears DSKCHG with a disk in the drive
 st STEP_PULSE
 ld x,#X_PRESENT
 jnf CHOICE,st_ret
 ld a,#0
 st CHANGED
st_ret:
 ret
step_in:
 ld a,#2
 and f,T1
 jnz st_ret
 ld a,HEAD
 cmp #79
 jc st_pulse
 inc HEAD
 jmp st_pulse

; Every 125 us.
fdc_time:
 ld a,WL
 or f,WH
 jz ft_units
 ld a,#0xff
 add m,WL
 jc ft_units
 dec WH
ft_units:
 ld a,POLL
 cmp #2
 jnc ft_step
 dec POLL
ft_step:
 dec FMS
 jnz fdc_time_done
 ld a,FMS_UNIT
 st FMS
 chk STEPPING
 jz fdc_time_done
 ld a,#4
 st SU
 jmp fdc_time_done

; ------------------------------------------------- data commands
execute:
 ld a,#A_ABORT        ; no T/C, no overrun
 st ACK
 ld a,#0
 st RQ
 st ST1
 st ST2
 st DRAIN
 st FIDX
 st COUNT
 st S_NE
 st S_GT
 st S_LT
 st SIDE
 ld a,#4
 and f,HU
 jz ex_side
 inc SIDE
ex_side:
 ld a,#1
 st PS
 ld a,#<fs_prepare
 st FST
 ld a,ND              ; EXM, 20h
 jz ex_status
 ld a,#0x20
ex_status:
 or a,#0x90
 st STM
 ld a,CLASS
 cmp #C_FORMAT
 jz ex_format
 cmp #C_READ_ID
 jz ex_read_id
 ld a,P0+1
 st EC
 ld a,P0+2
 st EH
 ld a,P0+3
 st ER
 ld a,P0+4
 st EN
 ld a,CLASS           ; DIO in the reads of the non-DMA mode
 cmp #C_WRITE
 jnc ex_read
 cmp #C_READ_TRACK
 jnz fdc_update
ex_read:
 chk ND
 jz fdc_update
 ld a,#0x40
 or m,STM
 jmp fdc_update
ex_format:
 ld a,#0
 st EC
 st EH
 st ER
 ld a,P0+1
 st EN
 jmp fdc_update
ex_read_id:
 ld a,#PCN
 add x,UNIT
 ld a,[2,x]
 st EC
 ld a,SIDE
 st EH
 ld a,#1
 st ER
 ld a,#2
 st EN
 jmp fdc_update

; Sectors of a track: 9 or 18.
sectors:
 ld x,#X_720
 jf CHOICE,sp_9
 ld a,#18
 ret
sp_9:
 ld a,#9
 ret
; Z: a sector of ER, side SIDE, 512 bytes is on the track of the head.
on_track:
 ld a,EC
 cmp HEAD
 jnz ot_ret
 ld a,EH
 cmp SIDE
 jnz ot_ret
 ld a,EN
 cmp #2
 jnz ot_ret
 dec a,ER             ; 0 is above any
 st T0
 ld x,#X_720
 ld a,#17
 jnf CHOICE,ot_limit
 ld a,#8
ot_limit:
 cmp T0
 jnc ot_no
 ld a,#0
ot_ret:
 ret
ot_no:
 ld a,#1
 ret
; Z: the medium of drive A can be read at this rate, in MFM.
readable:
 ld x,#X_PRESENT
 jnf CHOICE,ot_no
 ld a,#0x40
 and f,OPCODE
 jz ot_no
 ld x,#X_720
 ld a,#0
 jnf CHOICE,rd_rate
 ld a,#2
rd_rate:
 xor a,CCR
 and f,#3
 ret

prepare:
 ld a,CLASS
 cmp #C_WRITE
 jz pr_write
 cmp #C_WRITE_DELETED
 jz pr_write
 cmp #C_FORMAT
 jnz pr_readable
pr_write:
 call drive_a_selected
 jnz pr_not_protected
 ld x,#X_WRITABLE
 jf CHOICE,pr_not_protected
 ld a,#2
 st ST1
 jmp fail
pr_not_protected:
 ld a,CLASS
 cmp #C_FORMAT
 jnz pr_readable
 call drive_a_selected
 jnz no_mark
 ld x,#X_PRESENT
 jnf CHOICE,no_mark
 chk P0+2             ; SC
 jz format_no_sector
 jmp format_slot
pr_readable:
 ld a,CLASS
 cmp #C_READ_TRACK
 jz pr_check
 cmp #C_READ_ID
 jnz search
pr_check:
 call drive_a_selected
 jnz no_mark
 call readable
 jnz no_mark
 ld a,CLASS
 cmp #C_READ_TRACK
 jz to_locate
 ld a,HEAD            ; READ ID: sector 1
 st EC
 jmp succeed
no_mark:
 ld a,#1
 st ST1
; Give up after two index holes, 400 ms.
search_fails:
 ld a,#0x80
 st WL
 ld a,#0x0c
 st WH
 ld a,#<fs_no_mark
 jmp set_state
no_mark_wait:
 ld a,WL
 or f,WH
 jnz fdc_done
 jmp fail

search:
 call drive_a_selected
 jnz no_mark
 call readable
 jnz no_mark
 call on_track
 jz to_locate
 ld a,#4
 or m,ST1
 ld a,EC
 cmp HEAD
 jz search_fails
 ld a,#0x10           ; WC
 or m,ST2
 jmp search_fails
to_locate:
 ld a,#<fs_locate
set_state:
 st FST
 jmp fdc_done

; Address of the sector: 2 x ((2 x HEAD + SIDE) x sectors + sector - 1).
locate:
 ld a,CLASS
 cmp #C_READ_TRACK
 jnz lc_address
 ld a,ER              ; another ID than the ID register
 cmp PS
 jnz lc_other
 call on_track
 jz lc_address
lc_other:
 ld a,#4
 or m,ST1
lc_address:
 ld a,#0
 st BH
 ld a,HEAD
 add a,HEAD
 or a,SIDE
 st BL
 call double          ; x 2
 ld a,BL
 st T0
 ld a,BH
 st T1
 call double
 call double
 call double          ; x 16
 ld a,T1
 add m,BH
 ld a,T0
 add m,BL             ; x 18
 jnc lc_18
 inc BH
lc_18:
 ld x,#X_720
 jf CHOICE,lc_sector
 call double          ; x 36
lc_sector:
 ld a,CLASS
 cmp #C_READ_TRACK
 jz lc_track
 dec a,ER
 jmp lc_add
lc_track:
 dec a,PS
lc_add:
 st T0
 add a,T0
 add m,BL
 jnc lc_store
 inc BH
lc_store:
 ld a,BL
 st SECTOR
 ld a,BH
 st SECTOR_H
 ld a,#0
 st OFFSET
 ld a,CLASS
 cmp #C_FORMAT
 jz format_fill
 cmp #C_WRITE
 jz write_slot
 cmp #C_WRITE_DELETED
 jz write_slot
 jmp fetch
double:
 ld a,BH
 add m,BH
 ld a,BL
 add m,BL
 jnc db_ret
 inc BH
db_ret:
 ret

; ---- Disk to host: a byte from the image, then its slot.
fetch:
 jf MBUSY,to_fetch    ; an old request
 ld x,#X_PRESENT
 jnf CHOICE,fetch_absent
 ld a,#G_READ
 st GO
 ld a,#<fs_fetched
image_wait:           ; 2 s
 st FST
 ld a,#0x80
 st WL
 ld a,#0x3e
 st WH
 jmp fdc_done
to_fetch:
 ld a,#<fs_fetch
 jmp set_state
image_timeout:
 ld a,WL
 or f,WH
 jnz fdc_done
 jmp over
fetch_absent:
 ld a,CLASS
 cmp #C_READ_TRACK
 jnz no_data
 ld a,#4
 or m,ST1
 ld a,#0
 jmp have_byte
no_data:
 ld a,#4
 or m,ST1
 jmp fail
fetched:
 jf MBUSY,image_timeout
 ld x,#X_BAD
 jnf CHOICE,fetched_good
 ld a,#0x20
 or m,ST1
 ld a,#0x20
 or m,ST2
 ld a,CLASS
 cmp #C_READ_TRACK
 jnz fail
fetched_good:
 ld a,CLASS
 cmp #C_READ_DELETED  ; no sector of an image has a deleted mark
 jnz fetched_byte
 ld a,#0x20
 and f,OPCODE         ; SK: go to the next one
 jnz sector_skipped
fetched_byte:
 ld a,DISK_BYTE
have_byte:
 st DATA_OUT
 ld a,#G_ARM
 st GO
 ld a,#<fs_read_slot
 jmp set_state
read_slot:
 jf SLOT,fdc_done
 jf OVERRUN,over
 ld a,CLASS
 cmp #C_SCAN_EQUAL
 jc scan_byte
next_read:
 inc OFFSET
 jnz fetch
 ld a,#1
 and f,SECTOR
 jnz sector_end
 inc SECTOR
 jmp fetch
over:
 ld a,#0x10
 st ST1
 ld a,#0
 st ST2
 jmp fail
scan_byte:
 jf TC,succeed_end
 ld a,DATA_OUT
 cmp #0xff
 jz next_read
 ld a,DATA_IN
 cmp #0xff
 jz next_read
 cmp DATA_OUT
 jz next_read
 jc scan_less
 ld a,#1
 st S_GT
 st S_NE
 jmp next_read
scan_less:
 ld a,#1
 st S_LT
 st S_NE
 jmp next_read

; ---- Host to disk: a slot, then the byte to the image.
write_slot:
 jnf TC,ws_arm
 ld a,#1
 st DRAIN             ; zeros up to the end of the sector
ws_arm:
 ld a,#G_ARM
 st GO
 ld a,#<fs_write_slot
 jmp set_state
write_slot_end:
 jf SLOT,fdc_done
 jf OVERRUN,over
 ld a,#0
 chk DRAIN
 jnz ws_byte
 ld a,DATA_IN
ws_byte:
 st MEDIA_BYTE
write_byte:
 jf MBUSY,to_write_byte
 ld x,#X_PRESENT
 jnf CHOICE,no_data
 ld a,#G_WRITE
 st GO
 ld a,#<fs_written
 jmp image_wait
to_write_byte:
 ld a,#<fs_write_byte
 jmp set_state
written:
 jf MBUSY,image_timeout
 ld x,#X_BAD
 jf CHOICE,bad_data
 inc OFFSET
 jnz next_write
 ld a,#1
 and f,SECTOR
 jnz sector_end
 inc SECTOR
next_write:
 ld a,CLASS
 cmp #C_FORMAT
 jz write_byte
 jmp write_slot
bad_data:
 ld a,#0x20
 or m,ST1
 ld a,#0x20
 or m,ST2
 jmp fail

; ---- FORMAT: C, H, R, N of a sector from the host, then 512 bytes D.
format_slot:
 jf TC,format_end
 ld a,#G_ARM
 st GO
 ld a,#<fs_format_slot
 jmp set_state
format_slot_end:
 jf SLOT,fdc_done
 jf OVERRUN,over
 ld a,#EC
 add x,FIDX
 ld a,DATA_IN
 st [0,x]
 inc FIDX
 ld a,#4
 cmp FIDX
 jnz format_slot
 ld a,#0
 st FIDX
 call on_track
 jnz no_data
 ld a,#0x40
 and f,OPCODE
 jz no_data
 ld a,P0+1
 cmp #2
 jnz no_data
 jmp to_locate
format_fill:
 ld a,P0+4
 st MEDIA_BYTE
 jmp write_byte
format_no_sector:     ; SC = 0
 ld a,#0
 jmp with_code
format_sector_end:
 dec P0+2
 jz format_end
 jmp format_slot
format_end:
 inc ER
succeed:
 ld a,#0
 jmp with_code

; ---- The end of a sector.
sector_skipped:
 ld a,ER
 cmp EOT
 jz last_sector
 jmp next_sector
sector_end:
 ld a,CLASS
 cmp #C_FORMAT
 jz format_sector_end
 cmp #C_READ_TRACK
 jz track_sector_end
 cmp #C_READ_DELETED
 jz deleted_end
 jf TC,succeed_end
 ld a,CLASS
 cmp #C_SCAN_EQUAL
 jnc se_next
 jz se_equal
 cmp #C_SCAN_LOW
 jz se_low
 ld a,S_LT
 jmp se_met
se_low:
 ld a,S_GT
 jmp se_met
se_equal:
 ld a,S_NE
se_met:
 jz scan_met
se_next:
 ld a,#0
 st S_NE
 st S_GT
 st S_LT
 ld a,ER
 cmp EOT
 jnz next_sector
last_sector:
 ld a,#0x80
 and f,OPCODE
 jz end_of_cylinder
 chk SIDE
 jnz end_of_cylinder
 inc SIDE             ; MT: sector 1 of side 1
 ld a,#4
 or m,HU
 ld a,#1
 xor m,EH
 ld a,#1
 st ER
 jmp to_search
next_sector:
 ld a,CLASS
 cmp #C_SCAN_EQUAL
 jc ns_scan
 ld a,#1
 jmp ns_add
ns_scan:
 ld a,STP
ns_add:
 add m,ER
to_search:
 ld a,#<fs_search
 jmp set_state
end_of_cylinder:
 ld a,CLASS
 cmp #C_SCAN_EQUAL
 jc scan_not_met
 ld a,#0x80
 or m,ST1
 ld a,#0x40
 jmp finish
scan_not_met:
 ld a,#4
 st ST2
 jmp succeed_end
scan_met:
 chk S_NE
 jnz succeed_end
 ld a,#8
 st ST2
succeed_end:
 ld a,#0
 jmp finish
deleted_end:          ; not a deleted sector: CM, and the command ends
 ld a,#0x40
 or m,ST2
 jmp fail
track_sector_end:
 inc COUNT
 jf TC,ts_end
 ld a,COUNT
 cmp EOT
 jz ts_end
 inc ER
 ld a,PS
 inc PS
 st T0
 call sectors
 cmp T0
 jnz to_locate
 ld a,#1
 st PS
 jmp to_locate
ts_end:
 ld a,ST1
 or f,ST2
 jz succeed_end
 ld a,#0x40
; C, H, R and N after the last sector transferred. A: ST0 bits 7-6.
finish:
 st T0
 ld a,ER
 inc ER
 cmp EOT
 jnz fi_code
 ld a,#1
 st ER
 ld a,#0x80
 and f,OPCODE
 jz fi_cylinder
 ld a,#1
 xor m,EH
 chk SIDE
 jz fi_code
fi_cylinder:
 inc EC
fi_code:
 ld a,T0
 jmp with_code
fail:
 ld a,#0x40
with_code:
 or a,HU
 st R0
 ld a,ST1
 st R0+1
 ld a,ST2
 st R0+2
 ld a,EC
 st R0+3
 ld a,EH
 st R0+4
 ld a,ER
 st R0+5
 ld a,EN
 st R0+6
 ld a,#1
 st RESULT_INT
 ld a,#7
 jmp results

; ---- States.
.page 16
fs_reset:
 jmp fdc_done
fs_idle:
 jmp fdc_background
fs_command:
 jmp fdc_background
fs_result:
 jmp fdc_background
fs_prepare:
 jmp prepare
fs_no_mark:
 jmp no_mark_wait
fs_search:
 jmp search
fs_locate:
 jmp locate
fs_fetch:
 jmp fetch
fs_fetched:
 jmp fetched
fs_read_slot:
 jmp read_slot
fs_write_slot:
 jmp write_slot_end
fs_write_byte:
 jmp write_byte
fs_written:
 jmp written
fs_format_slot:
 jmp format_slot_end
