; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; In place of the BIOS (tools/test_sidi_serial.py): COM1 at 3F8h with the TXD
; pin joined to the RXD pin.
; Port 2F0h: E1nn, E2nn the errors of each phase (at most FFh), F0FF the end.
 cpu 286
 org 0
 times 10000h db 0FFh
s: cli
 cld
 xor ax,ax
 mov ds,ax
 mov ss,ax
 mov sp,7000h
%macro put 2
 mov dx,%1
 mov al,%2
 out dx,al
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
 put 3F9h,0
 put 3FBh,80h                ; divisor 1, 115,200 baud
 put 3F8h,1
 put 3F9h,0
 put 3FBh,3                  ; 8 data bits, no parity, one stop bit
 put 3FCh,0                  ; not the internal loop
 mov dx,3F8h
 in al,dx
 mov dx,3FEh
 in al,dx                    ; clears the change bits
; 1: every byte comes back through the pins.
 xor bp,bp
 xor bx,bx
p1: mov dx,3F8h
 mov al,bl
 out dx,al
 mov dx,3FDh
 mov cx,400h
p1w: in al,dx
 test al,1
 jnz p1g
 loop p1w
 inc bp
 cmp bp,8                    ; nothing comes: enough
 jae p1e
 jmp short p1n
p1g: test al,1Eh             ; overrun, parity, framing, break
 jz $+3
 inc bp
 mov dx,3F8h
 in al,dx
 cmp al,bl
 je p1n
 inc bp
p1n: inc bl
 jnz p1
p1e:
 result 1
; 2: DTR and RTS reach no input: the modem lines stay inactive and unchanged.
 xor bp,bp
 put 3FCh,3
 put 3FCh,0
 put 3FCh,3
 mov dx,3FEh
 in al,dx
 test al,al
 jz $+3
 inc bp
 result 2
 mov ax,0F0FFh
 mov dx,2F0h
 out dx,ax
 hlt
 times 1FFF0h-($-$$) db 0FFh
 jmp 0F000h:0
 times 20000h-($-$$) db 0FFh
