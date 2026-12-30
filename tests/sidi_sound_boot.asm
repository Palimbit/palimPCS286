; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; Sound Blaster program of tools/test_sidi_sound.py: finds the card at 220h
; (DSP reset and version, a mixer register, the FM chip's timer 1 at 388h)
; and plays a block of BLOCK bytes again and again through DMA channel 1 in
; the DSP's auto-initialize mode at 20,000 samples a second, a square of 40
; samples (500 Hz), counting the card's interrupts on IRQ (5 unless given).
; Built two ways:
;  as a boot sector for the whole machine, where each step is a word on port
;   2F0h and then waits for a key, which the host sends when it has measured
;   the audio pin: F200 before the card plays, F210 playing, F211 playing
;   with the left voice level at 0, F212 after the last block, F0FF the end
;   (no key);
;  with BENCH for tests/sidi_sound_tb.sv, at 1000:0100 with no BIOS, where a
;   step is its low byte at RES and two more interrupts, and the last one
;   a pause longer than a block; RES+10 is what port 1F6h reads and RES+11
;   is A5h if port 38Ah reads the same as 388h.
; Results at RES: +0 step or EEh (not found), +2 DSP reset byte, +3 +4
; version, +5 mixer register 22h read back, +6 +7 FM status before and after
; timer 1 (bits 7-5), +8 interrupts counted when the DSP was told to leave
; the mode, +9 at the end. The boot sector sends +2 to +9 to port 2F0h as
; E0vv to E7vv before the end.
 cpu 286
%ifndef IRQ
%define IRQ 5
%endif
%ifdef BENCH
 org 100h
%define PAGE 1
%define BUF 4000h
%define RES 3000h
%define BLOCK 40
%define TRIES 800h
%else
 org 7C00h
 jmp short start
 nop
 db 'PALIMSB '
 dw 512
 db 1
 dw 1
 db 2
 dw 224,2880
 db 0F0h
 dw 9,18,2
 times 24 db 0
%define PAGE 0
%define BUF 8000h
%define RES 0600h
%define BLOCK 400
%define TRIES 0
%endif
start: cli
%ifdef BENCH
 mov ax,1000h
 mov ds,ax
 mov ss,ax
 mov sp,0800h
 mov al,11h             ; both interrupt controllers, vectors 08h and 70h
 out 20h,al
 out 0A0h,al
 mov al,08h
 out 21h,al
 mov al,70h
 out 0A1h,al
 mov al,04h
 out 21h,al
 mov al,02h
 out 0A1h,al
 mov al,01h
 out 21h,al
 out 0A1h,al
 mov al,0FFh
 out 0A1h,al
 out 21h,al
 mov al,0C0h            ; DMA channel 4: the cascade of channels 0 to 3
 out 0D6h,al
 xor al,al
 out 0D4h,al
 mov dx,1F6h            ; another device of the I/O channel
 in al,dx
 mov [RES+10],al
 mov dx,388h             ; the FM status is at 38Ah too
 in al,dx
 mov ah,al
 mov dx,38Ah
 in al,dx
 xor al,ah
 xor al,0A5h
 mov [RES+11],al
%else
 xor ax,ax
 mov ds,ax
 mov ss,ax
 mov sp,7C00h
%endif
 cld
 xor ax,ax
 mov es,ax
 mov word [es:(8+IRQ)*4],isr
 mov [es:(8+IRQ)*4+2],cs
 in al,21h
 and al,~(1<<IRQ) & 0FFh
 out 21h,al
 push ds
 pop es
 sti
 mov bx,RES
 mov dx,226h            ; DSP reset
 mov al,1
 out dx,al
 call pause
 dec ax
 out dx,al
 call dspread
 mov [bx+2],al
 mov al,0E1h            ; version
 call dspwrite
 call dspread
 mov [bx+3],al
 call dspread
 mov [bx+4],al
 mov ax,0EE22h          ; mixer: master level
 call mixer
 in al,dx
 mov [bx+5],al
 call timers            ; FM: timer 1 at 80 us
 mov [bx+6],al
 mov dx,388h            ; register 02h = FFh in one word
 mov ax,0FF02h
 out dx,ax
 call pause
 mov ax,2104h
 call fm
 mov cx,600
wait1: loop wait1
 call timers
 mov [bx+7],ah
 mov si,0C0h            ; FM: the nine feedback registers to 0
clear: mov ax,si
 call fm
 inc si
 cmp si,0C9h
 jne clear
 lea si,[bx+2]
 mov di,found
 mov cx,6
 repe cmpsb
 je present
 mov byte [bx],0EEh
 jmp finish
present:
%ifndef BENCH
 mov ax,0F200h
 call step
%endif
 mov di,BUF             ; the block
 mov dx,BLOCK/40
fill: mov al,0E0h
 mov cx,20
 rep stosb
 mov al,20h
 mov cl,20
 rep stosb
 dec dx
 jnz fill
 mov al,5               ; DMA channel 1: single, auto-initialize, memory to card
 out 0Ah,al
 out 0Ch,al
 mov al,59h
 out 0Bh,al
 mov al,BUF & 255
 out 02h,al
 mov al,BUF >> 8
 out 02h,al
 mov al,PAGE
 out 83h,al
 mov al,(BLOCK-1) & 255
 out 03h,al
 mov al,(BLOCK-1) >> 8
 out 03h,al
 mov al,1
 out 0Ah,al
 mov ax,0EE04h          ; voice level
 call mixer
 mov si,play
 mov cx,7
send: lodsb
 call dspwrite
 loop send
 mov ax,0F210h
 call step
 mov ax,00E04h          ; left voice level 0
 call mixer
 mov ax,0F211h
 call step
 mov al,[irqs]
 mov [bx+8],al
 mov ah,al
 mov al,0DAh            ; leave auto-initialize at the end of the block
 call dspwrite
ends: cmp ah,[irqs]
 je ends
 mov ax,0F212h
%ifdef BENCH
 mov [bx],al
 mov cx,1800h           ; longer than a block
last: loop last
%else
 call step
%endif
 mov al,[irqs]
 mov [bx+9],al
%ifndef BENCH
 mov si,RES+2           ; what was found, for the host: E0vv to E7vv
 mov ah,0E0h
tell: lodsb
 call out0
 inc ah
 cmp ah,0E8h
 jne tell
%endif
finish: mov ax,0F0FFh
%ifdef BENCH
 mov [bx],al
%else
 call out0
%endif
stop: hlt
 jmp stop
isr: push ax
 push dx
 inc byte [cs:irqs]
 mov dx,22Eh            ; the card's acknowledge
 in al,dx
 mov al,20h
 out 20h,al
 pop dx
 pop ax
 iret
; AL to the DSP when it takes it.
dspwrite: push ax
 push cx
 mov dx,22Ch
 mov cx,TRIES
busy: in al,dx
 test al,80h
 loopnz busy
 pop cx
 pop ax
 out dx,al
 ret
; A byte from the DSP when it has one.
dspread: mov dx,22Eh
 mov cx,TRIES
none: in al,dx
 test al,80h
 loopz none
 mov dl,2Ah
 in al,dx
 ret
; AH to mixer register AL; DX is left at the data port.
mixer: mov dx,224h
 out dx,al
 inc dx
 mov al,ah
 out dx,al
 ret
; Both FM timers stopped and their flags cleared; bits 7-5 of the status
; before in AH and after in AL.
timers: mov dx,388h
 in al,dx
 and al,0E0h
 push ax
 mov ax,6004h
 call fm
 mov ax,8004h
 call fm
 mov dx,388h
 in al,dx
 and al,0E0h
 pop cx
 mov ah,cl
 ret
; AH to FM register AL.
fm: mov dx,388h
 out dx,al
 call pause
 inc dx
 mov al,ah
 out dx,al
pause: push cx
 mov cx,60
idle: loop idle
 pop cx
 ret
%ifdef BENCH
step: mov [bx],al
 mov al,[irqs]
 add al,2
more: cmp al,[irqs]
 jne more
 ret
%else
step: call out0
 xor ah,ah
 int 16h
 ret
out0: push dx
 mov dx,2F0h
 out dx,ax
 pop dx
 ret
%endif
found: db 0AAh,3,2,0EEh,0,0C0h
; speaker on, time constant 206 (50 us), block length, auto-initialize output
play: db 0D1h,40h,0CEh,48h,(BLOCK-1) & 255,(BLOCK-1) >> 8,1Ch
irqs: db 0
%ifndef BENCH
 times 510-($-$$) db 0
 dw 0AA55h
%endif
