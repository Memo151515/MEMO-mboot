[org 0x7C00]
[bits 16]

start:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    mov [boot_drive], dl   

    mov si, msg_stage1
    call print_string

    mov bx, 0x7E00      
    mov dh, 8            ; stage 2 = 8 sectors (4 KiB)
    mov dl, [boot_drive]
    call disk_load

    jmp 0x7E00           

boot_drive db 0

disk_load:
    push dx
    mov ah, 0x02          
    mov al, dh             
    mov ch, 0x00           
    mov dh, 0x00           
    mov cl, 0x02           
    int 0x13
    jc disk_error
    pop dx
    cmp al, dh
    ret

disk_error:
    mov si, msg_disk_error
    call print_string
.hang:
    hlt
    jmp .hang

print_string:
    lodsb
    or al, al
    jz .done
    mov ah, 0x0E
    mov bh, 0
    int 0x10
    jmp print_string
.done:
    ret

msg_stage1 db "MBoot Stage 1: OK", 13, 10, 0
msg_disk_error db "Disk read error!", 0

times 510 - ($ - $$) db 0
dw 0xAA55