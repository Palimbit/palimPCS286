; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; Picture and sound boot sector for tools/test_sidi_av.py. Each step is a word
; on port 2F0h and then waits for a key, which the host sends when it has
; measured the pins:
;  F1mm  video mode mm set by INT 10h and filled with lit dots
;  F2nn  sound: 00 none, 01 speaker 1 kHz, 02 speaker and FM 500 Hz, 03 FM,
;        04 timer 2 gate off with the speaker bit on, 05 gate on and bit off
;  F0FF  the end (no key)
 cpu 286
 org 7C00h
 jmp short start
 nop
 db 'PALIMAV '
 dw 512
 db 1
 dw 1
 db 2
 dw 224,2880
 db 0F0h
 dw 9,18,2
 times 24 db 0
start: cli
 xor ax,ax
 mov ds,ax
 mov ss,ax
 mov sp,7C00h
 sti
 cld
 mov si,modes
video: lodsb
 cmp al,0FFh
 je sound
 push ax
 push si
 xor ah,ah
 int 10h
 pop si
 lodsb                  ; segment, high byte
 mov ah,al
 xor al,al
 mov es,ax
 lodsw                  ; AL fill byte, AH words / 256
 mov ch,ah
 xor cl,cl
 mov ah,al
 xor di,di
 rep stosw
 pop ax
 mov ah,0F1h
 call step
 jmp video
sound: mov ax,0F200h
 call step
 mov al,0B6h            ; timer 2, mode 3, 1193182 / 1193 Hz
 out 43h,al
 mov al,0A9h
 out 42h,al
 mov al,04h
 out 42h,al
 mov al,3
 call port61
 mov ax,0F201h
 call step
 mov cx,12              ; channel 1: a sine of 659 * 49716 / 65536 Hz
fmreg: call fmpair
 loop fmreg
 mov ax,0F202h
 call step
 mov al,0
 call port61
 mov ax,0F203h
 call step
 call fmpair            ; key off
 mov al,2
 call port61
 mov ax,0F204h
 call step
 mov al,1
 call port61
 mov ax,0F205h
 call step
 mov ax,0F0FFh
 call out0
stop: hlt
 jmp stop
; AL to bits 1:0 of port 61h.
port61: mov ah,al
 in al,61h
 and al,0FCh
 or al,ah
 out 61h,al
 ret
; The next register and value of the table to the card.
fmpair: mov dx,388h
 lodsb
 out dx,al
 call pause
 inc dx
 lodsb
 out dx,al
pause: push cx
 mov cx,60
idle: loop idle
 pop cx
 ret
step: call out0
 xor ah,ah
 int 16h
 ret
out0: push dx
 mov dx,2F0h
 out dx,ax
 pop dx
 ret
; mode, segment / 256, fill byte, words / 256
modes: db 03h,0B8h,0FFh,08h
 db 01h,0B8h,0FFh,08h
 db 04h,0B8h,0FFh,20h
 db 06h,0B8h,0FFh,20h
 db 0Dh,0A0h,0FFh,20h
 db 13h,0A0h,00Fh,7Dh
 db 10h,0A0h,0FFh,38h
 db 12h,0A0h,0FFh,4Ch
 db 03h,0B8h,0FFh,08h
 db 0FFh
; the card: register, value
 db 01h,20h, 20h,01h, 40h,3Fh, 60h,0F0h, 80h,0FFh
 db 23h,21h, 43h,00h, 63h,0F0h, 83h,0Fh, 0C0h,00h, 0A0h,93h, 0B0h,32h
 db 0B0h,12h
 times 510-($-$$) db 0
 dw 0AA55h
