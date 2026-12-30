; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; In place of the BIOS (tools/test_sidi_ems.py): the expanded memory card.
; Port 2F0h: F1nn a phase starts, E0nn its errors (at most FFh), F0FF the end.
 cpu 286
 org 0
 times 10000h db 0FFh
s: cli
 cld
 xor ax,ax
 mov ds,ax
 mov ss,ax
 mov sp,7000h
 mov ax,0D000h
 mov es,ax
%macro phase 1
 mov ax,0F100h+%1
 mov dx,2F0h
 out dx,ax
 xor bp,bp
%endmacro
%macro result 1
 mov ax,bp
 mov dx,2F0h
 cmp ax,0FFh
 jbe %%few
 mov ax,0FFh
%%few: mov ah,0E0h+%1
 out dx,ax
%endmacro
; Main memory at 10000h, to see that it stays.
 mov ax,1000h
 mov ds,ax
 xor di,di
 mov cx,400h
keep: mov [di],di
 add di,14
 loop keep
; 1: with no page set the window has no memory. Then pages 80h and FFh.
 phase 1
 mov bx,0FFFFh
p1: mov word [es:1234h],5A5Ah
 mov word [es:0FFFEh],5A5Ah
 cmp word [es:1234h],0FFFFh
 je p1a
 inc bp
p1a: cmp word [es:0FFFEh],0FFFFh
 je p1b
 inc bp
p1b: mov dx,260h
 mov al,80h
 out dx,al
 mov dx,263h
 mov al,0FFh
 out dx,al
 inc bx
 jz p1
 result 1
; 2: every page through one quarter after another: four words and two bytes.
 phase 2
 xor bx,bx
p2: call select
 call place
 mov [es:di],ax
 xor ax,5555h
 mov [es:di+1001h],ax       ; an odd address
 xor ax,0F0Fh
 mov [es:di+2000h],al
 mov [es:di+2001h],ah
 not ax
 mov [es:di+3FFEh-800h],ax
 inc bx
 cmp bl,80h
 jne p2
 xor bx,bx
p2r: mov dx,3                 ; read it back through another quarter
 call select_other
 call place_other
 cmp [es:di],ax
 je $+3
 inc bp
 xor ax,5555h
 cmp [es:di+1001h],ax
 je $+3
 inc bp
 xor ax,0F0Fh
 cmp [es:di+2000h],ax
 je $+3
 inc bp
 not ax
 cmp [es:di+3FFEh-800h],al
 je $+3
 inc bp
 inc bx
 cmp bl,80h
 jne p2r
 result 2
; 3: four quarters at once with four pages, a string copy across two of them.
 phase 3
 mov dx,260h
 mov al,11h
p3: out dx,al
 inc dx
 add al,22h
 cmp dl,64h
 jne p3
 mov ax,2000h
 mov ds,ax
 xor si,si
 mov cx,400h
p3f: mov ax,si
 imul ax,ax,7919
 mov [si],ax
 add si,2
 loop p3f
 xor si,si
 mov di,3C00h
 mov cx,400h
 rep movsw
 push ds
 push es
 pop ds
 pop es
 mov si,3C00h
 xor di,di
 mov cx,400h
 repe cmpsw
 je p3a
 inc bp
p3a: push ds
 push es
 pop ds
 pop es
 mov dx,263h                 ; the page that was at the second quarter
 mov al,33h
 out dx,al
 mov ax,[400h]
 cmp [es:0C000h],ax
 je p3b
 inc bp
p3b: result 3
; 4: the ports do not read back, a word written to 260h sets two pages, main
; memory and the BIOS are as they were.
 phase 4
 mov dx,260h
 in al,dx
 cmp al,0FFh
 je p4a
 inc bp
p4a: mov ax,3311h
 out dx,ax
 mov ax,[400h]
 cmp [es:4000h],ax
 je p4b
 inc bp
p4b: mov ax,1000h
 mov ds,ax
 xor di,di
 mov cx,400h
p4c: cmp [di],di
 je p4d
 inc bp
p4d: add di,14
 loop p4c
 cmp word [cs:mark-s],0C35Ah
 je p4e
 inc bp
p4e: result 4
 mov dx,2F0h
 mov ax,0F0FFh
 out dx,ax
 hlt
mark: dw 0C35Ah
; Page bl to quarter bl & 3.
select: mov dx,260h
 mov al,bl
 and al,3
 add dl,al
 mov al,bl
 out dx,al
 ret
select_other: mov dx,260h
 mov al,bl
 not al
 and al,3
 add dl,al
 mov al,bl
 out dx,al
 ret
; di: an even place of the page in its quarter, ax: what goes there.
place: mov ax,bx
 jmp short pl
place_other: mov ax,bx
 not ax
pl: and ax,3
 shl ax,14
 mov di,ax
 mov ax,bx
 shl ax,3
 or di,ax
 mov ax,bx
 imul ax,ax,40503
 add ax,1234h
 ret
 times 1FFF0h-($-$$) db 0FFh
 jmp 0F000h:0
 times 20000h-($-$$) db 0FFh
