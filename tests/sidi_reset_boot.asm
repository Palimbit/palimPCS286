; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; In place of the BIOS (tools/test_sidi_reset.py): the word F1A5h on port 2F0h
; when it starts, then main and display memory without a pause, or with -DPORT=n
; reads of that port; the word E1A5h there after every 8,000 accesses.
 cpu 286
 org 0
 times 10000h db 0FFh
s: cli
 cld
 mov dx,2F0h
 mov ax,0F1A5h
 out dx,ax
 xor ax,ax
 mov ds,ax
 mov ax,2000h
 mov es,ax
%ifdef PORT
 mov dx,3C2h            ; color addresses: Input Status 1 at 3DAh
 mov al,67h
 out dx,al
%endif
again:
%ifdef PORT
 mov dx,PORT
 mov cx,2000
next:
 times 4 in al,dx
 loop next
%else
 xor si,si
 xor di,di
 mov cx,4000h
 rep movsw
%endif
 mov dx,2F0h
 mov ax,0E1A5h
 out dx,ax
 jmp again
 times 1FFF0h-($-$$) db 0FFh
 jmp 0F000h:0
 times 20000h-($-$$) db 0FFh
