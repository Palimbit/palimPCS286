; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; Test boot sector: reads tracks of drive A and sectors of the disk, writes and
; reads back one of each, takes keys and mouse packets, changes a CMOS byte,
; and waits for another floppy.
; Results are words on port 2F0h: tag in the high byte.
 cpu 286
 org 7C00h
 jmp short start
 nop
 db 'PALIMTST'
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
 mov ax,0A000h
 call out0
; mouse
 push ds
 pop es
 mov ax,0C205h
 mov bh,3
 int 15h
 mov al,ah
 mov ah,0B1h
 call flag
 mov ax,0C207h
 mov bx,mouse
 int 15h
 mov al,ah
 mov ah,0B2h
 call flag
 mov ax,0C200h
 mov bh,1
 int 15h
 mov al,ah
 mov ah,0B3h
 call flag
; seven tracks to 1000:0000 on
 mov ax,1000h
 mov es,ax
 xor bx,bx
 xor si,si
track: mov ax,si
 shr ax,1
 mov ch,al
 mov cl,1
 mov dh,0
 adc dh,0
 mov dl,0
 mov di,3
again: mov ax,0212h
 int 13h
 jnc good
 mov al,ah
 mov ah,0E1h
 call out0
 mov ah,0
 int 13h
 dec di
 jnz again
good: mov ax,si
 mov ah,0A1h
 call out0
 call keys
 add bx,2400h
 inc si
 cmp si,7
 jb track
; the last sector of the disk, written with other bytes and read back
 mov bx,0
 mov ax,2000h
 mov es,ax
 mov cx,256
 mov di,0
 mov ax,5AA5h
fill: stosw
 add ax,1235h
 loop fill
 mov ax,0301h
 mov cx,4F12h
 mov dx,0100h
 int 13h
 mov al,ah
 mov ah,0C1h
 call flag
 mov ax,0201h
 mov bx,200h
 mov cx,4F12h
 mov dx,0100h
 int 13h
 mov al,ah
 mov ah,0C2h
 call flag
 call keys
; the fixed disk: 8 sectors at 2000:1000, one written back
 mov ax,0208h
 mov bx,1000h
 mov cx,0203h
 mov dx,0180h
 int 13h
 mov al,ah
 mov ah,0D1h
 call flag
 mov ax,0301h
 xor bx,bx
 mov cx,0911h
 mov dx,0380h
 int 13h
 mov al,ah
 mov ah,0D2h
 call flag
 mov ax,0201h
 mov bx,400h
 mov cx,0911h
 mov dx,0380h
 int 13h
 mov al,ah
 mov ah,0D3h
 call flag
 mov al,34h
 out 70h,al
 jmp $+2
 mov al,96h
 out 71h,al
 mov ax,0AFFFh
 call out0
; another floppy: the change line, then a sector of the new one
wait1: call keys
 mov ah,16h
 mov dl,0
 int 13h
 jnc wait1
 mov al,ah
 mov ah,0B6h
 call out0
 mov ax,2000h
 mov es,ax
 mov di,4
newdisk: mov ax,0201h
 mov bx,600h
 mov cx,0002h
 mov dx,0
 int 13h
 mov al,ah
 mov ah,0B7h
 call flag
 jnc over
 mov ah,0
 int 13h
 dec di
 jnz newdisk
over: mov ax,0AFFEh
 call out0
last: call keys
 jmp last
; AH gets bit 3 with carry, which is kept.
flag: pushf
 jnc plain
 or ah,8
plain: call out0
 popf
 ret
out0: push dx
 mov dx,2F0h
 out dx,ax
 pop dx
 ret
keys: mov ah,1
 int 16h
 jz none
 mov ah,0
 int 16h
 mov al,ah
 mov ah,0A5h
 call out0
 jmp keys
none: ret
mouse: push bp
 mov bp,sp
 push ax
 mov al,[bp+12]
 mov ah,0A6h
 call out0
 mov al,[bp+10]
 mov ah,0A7h
 call out0
 mov al,[bp+8]
 mov ah,0A8h
 call out0
 pop ax
 pop bp
 retf
 times 510-($-$$) db 0
 dw 0AA55h
