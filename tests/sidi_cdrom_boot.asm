; SPDX-License-Identifier: GPL-3.0-or-later
; Copyright (c) 2026 rtzor (Palimbit).
; CD-ROM program of tools/test_sidi_cdrom_machine.py, a boot sector for the
; whole machine. It reads the ports of both IDE channels, resets the second
; one (SRST), identifies its device (IDENTIFY PACKET DEVICE), reads sectors 16
; to 18 of the disc with one PACKET and READ(10), counting the interrupts on IRQ 15,
; and then reads the first sector of the fixed disk.
; Each result is a word on port 2F0h, C0vv, C1vv and so on, in this order:
;  ports 3F6h, 3F7h, 1F7h, 376h, 377h and 16Fh as found;
;  Status with SRST set; after SRST Error, Sector Count, Sector Number,
;  Cylinder Low, Cylinder High, Device/Head, Status;
;  IDENTIFY PACKET DEVICE: Status at the interrupt, high bytes of words 0 and
;  49, Status after the block;
;  PACKET: Sector Count when the packet is asked for; Status and Sector Count
;  at the interrupt of the first block, Cylinder Low and High; Status at the
;  interrupt of the second and of the third block; Status and Sector Count
;  at the last interrupt; interrupts counted; sum of the 6,144 bytes, low and
;  high;
;  fixed disk: Status with the sector ready, sum of its 512 bytes, low and
;  high; Status of the second channel, interrupts counted; FFh.
 cpu 286
 org 7C00h
 jmp short start
 nop
 db 'PALIMCD '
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
 mov es,ax
 mov ss,ax
 mov sp,7C00h
 mov word [77h*4],isr
 mov [77h*4+2],ax
 in al,0A1h
 and al,7Fh
 out 0A1h,al
 in al,21h
 and al,0FBh
 out 21h,al
 sti
 cld
 mov bh,0C0h
 mov si,ports
 mov cx,6
found: lodsw
 xchg dx,ax
 in al,dx
 call report
 loop found
 mov dx,376h
 mov al,4
 out dx,al
 mov dx,177h
 in al,dx
 call report
 mov dx,376h
 xor al,al
 out dx,al
 mov dx,171h
after: in al,dx
 call report
 inc dx
 cmp dx,178h
 jb after
 mov dx,177h            ; IDENTIFY PACKET DEVICE
 mov al,0A1h
 out dx,al
 call wait_irq
 mov cx,256
 call block
 mov al,[8001h]
 call report
 mov al,[8000h+99]
 call report
 mov dx,177h
 in al,dx
 call report
 mov dx,171h            ; PACKET, limit 2,048 bytes
 xor al,al
 out dx,al
 mov dx,174h
 out dx,al
 inc dx
 mov al,8
 out dx,al
 mov dx,177h
 mov al,0A0h
 out dx,al
 mov dx,376h
 call ready
 mov dx,172h
 in al,dx
 call report
 mov si,packet
 mov cx,6
 mov dx,170h
 rep outsw
 call wait_irq
 mov dx,172h
 in al,dx
 call report
 mov dx,174h
 in al,dx
 call report
 mov dx,175h
 in al,dx
 call report
 mov di,8000h
 mov cx,1024
 mov dx,170h
 rep insw
 call wait_irq
 mov ch,4
 mov dx,170h
 rep insw
 call wait_irq
 mov ch,4
 mov dx,170h
 rep insw
 call wait_irq
 mov dx,172h
 in al,dx
 call report
 mov al,[count]
 call report
 mov cx,6144
 call sum
 mov dx,1F2h            ; the fixed disk: READ SECTORS, cylinder 0, head 0, sector 1
 mov al,1
 out dx,al
 inc dx
 out dx,al
 inc dx
 xor al,al
 out dx,al
 inc dx
 out dx,al
 inc dx
 mov al,0A0h
 out dx,al
 inc dx
 mov al,20h
 out dx,al
 mov dx,3F6h
 call ready
 call report
 mov cx,256
 mov dx,1F0h
 call block2
 mov cx,512
 call sum
 mov dx,177h
 in al,dx
 call report
 mov al,[count]
 call report
 mov al,0FFh
 call report
stop: hlt
 jmp stop
; al to port 2F0h with the number of the result above it.
report: push dx
 mov ah,bh
 mov dx,2F0h
 out dx,ax
 inc bh
 pop dx
 ret
; Until BSY is clear and DRQ set at port dx.
ready: in al,dx
 test al,80h
 jnz ready
 test al,08h
 jz ready
 ret
wait_irq: cmp byte [flag],0
 je wait_irq
 mov byte [flag],0
 mov dx,177h
 in al,dx
 jmp report
block: mov dx,170h
block2: mov di,8000h
 rep insw
 ret
; The sum of cx bytes at 8000h, as two results.
sum: mov si,8000h
 xor dx,dx
 xor ax,ax
sum1: lodsb
 add dx,ax
 loop sum1
 mov al,dl
 call report
 mov al,dh
 jmp report
isr: push ax
 inc byte [count]
 mov byte [flag],1
 mov al,20h
 out 0A0h,al
 out 20h,al
 pop ax
 iret
ports: dw 3F6h,3F7h,1F7h,376h,377h,16Fh
packet: db 28h,0,0,0,0,16,0,0,3,0,0,0
count: db 0
flag: db 0
 times 510-($-$$) db 0
 dw 0AA55h
